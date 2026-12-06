'use strict';

// One request from the app: {"type": "...", "id": "..."} with the person's
// sign-in token. Nothing here depends on where the server is hosted.

const { EVENTS, Refused } = require('./events');
const { selectRecipients } = require('./recipients');
const { deliver } = require('./send');

/** The places the app is served from. Other websites are turned away. */
const APP_ORIGINS = [
  'https://lukulu-bread-of-life.web.app',
  'https://kasonde-bbuku.web.app',
  'https://lukulu-bread-of-life.firebaseapp.com',
  'https://kasonde-bbuku.firebaseapp.com',
];

/** Alerts already sent. The database rules give the app no way into it. */
const SENT = 'push_sent';

/** A database record's id: never a path. */
const RECORD_ID = /^[A-Za-z0-9_-]{1,128}$/;

function reply(status, body, origin) {
  const headers = { 'Cache-Control': 'no-store', Vary: 'Origin' };
  if (origin && APP_ORIGINS.includes(origin)) {
    headers['Access-Control-Allow-Origin'] = origin;
    headers['Access-Control-Allow-Methods'] = 'POST, OPTIONS';
    headers['Access-Control-Allow-Headers'] = 'Authorization, Content-Type';
    headers['Access-Control-Max-Age'] = '86400';
  }
  return { status, headers, body };
}

/** Claims an alert, so it is sent once even if asked for twice. */
async function claim(db, name, uid, now) {
  const ref = db.collection(SENT).doc(name);
  try {
    // `create` fails if the document is already there.
    await ref.create({ by: uid, at: new Date(now) });
  } catch (e) {
    if (e && (e.code === 6 || e.code === 'already-exists')) return null;
    throw e;
  }
  return ref;
}

/**
 * @param {{method: string, origin?: string, authorization?: string, body?: unknown}} request
 * @param {{db: object, messaging: object, verifyIdToken: (t: string) => Promise<{uid: string}>,
 *          now?: () => number, log?: (line: string) => void}|null} deps  null if the server has no key yet
 */
async function handle(request, deps) {
  const { method, origin } = request;
  // Opening the address in a browser says whether the server is set up.
  if (method === 'GET') return reply(200, { ok: true, configured: deps !== null }, origin);
  if (origin && !APP_ORIGINS.includes(origin)) return reply(403, { ok: false }, origin);
  if (method === 'OPTIONS') return reply(204, null, origin);
  if (method !== 'POST') return reply(405, { ok: false }, origin);
  if (!deps) return reply(503, { ok: false, error: 'not set up yet' }, origin);

  const token = /^Bearer (.+)$/.exec(request.authorization || '');
  let uid;
  try {
    uid = token ? (await deps.verifyIdToken(token[1])).uid : null;
  } catch (_) {
    uid = null;
  }
  if (!uid) return reply(401, { ok: false, error: 'please sign in' }, origin);

  const { type, id } = request.body && typeof request.body === 'object' ? request.body : {};
  if (typeof type !== 'string' || !Object.prototype.hasOwnProperty.call(EVENTS, type)
      || typeof id !== 'string' || !RECORD_ID.test(id)) {
    return reply(400, { ok: false, error: 'bad request' }, origin);
  }

  const log = deps.log || (() => {});
  const now = deps.now ? deps.now() : Date.now();
  let marker = null;
  try {
    const profile = await deps.db.collection('users').doc(uid).get();
    const caller = profile.exists ? profile.data() : null;
    if (!caller) throw new Refused(403, 'no profile');
    const alert = await EVENTS[type]({ db: deps.db, id, uid, caller, now });

    marker = await claim(deps.db, alert.once, uid, now);
    if (!marker) return reply(200, { ok: true, already: true }, origin);

    const users = (await deps.db.collection('users').get()).docs
      .map((d) => ({ uid: d.id, ...d.data() }));
    const uids = selectRecipients(users, alert.who);
    const result = await deliver(deps, uids, alert.message);
    log(`${type}: ${uids.length} people, ${result.devices} devices, ${result.sent} sent, ${result.removed} removed`);
    // Keep what happened beside the record that stops a repeat, so a missing
    // alert can be looked into later. Counts and Google's error names only.
    try {
      await marker.update({
        people: uids.length, devices: result.devices, sent: result.sent,
        removed: result.removed, errors: result.errors || [],
      });
    } catch (_) { /* the alert was sent; this note is only a help */ }
    return reply(200, { ok: true }, origin);
  } catch (e) {
    if (e instanceof Refused) {
      log(`${type} refused: ${e.message}`);
      return reply(e.status, { ok: false, error: e.message }, origin);
    }
    // Let it be asked for again.
    if (marker) await marker.delete().catch(() => {});
    log(`${type} failed: ${e && e.message}`);
    return reply(500, { ok: false, error: 'could not send' }, origin);
  }
}

module.exports = { handle, APP_ORIGINS, SENT };
