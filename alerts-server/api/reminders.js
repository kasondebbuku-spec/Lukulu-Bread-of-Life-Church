'use strict';

// Started once a day by the host's scheduler (see vercel.json): reminds members
// whose pledge falls due soon. Only the scheduler may start it: the host sends
// the secret kept in the environment variable CRON_SECRET, and until that is set
// this does nothing at all.

const { timingSafeEqual } = require('crypto');
const { dependencies } = require('../lib/deps');
const { runReminders } = require('../lib/reminders');

/** null while no secret is set, otherwise whether this request carries it. */
function authorised(req) {
  const secret = process.env.CRON_SECRET || '';
  if (!secret) return null;
  const got = Buffer.from(String((req.headers && req.headers.authorization) || ''));
  const want = Buffer.from(`Bearer ${secret}`);
  return got.length === want.length && timingSafeEqual(got, want);
}

function send(res, status, body) {
  res.statusCode = status;
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Content-Type', 'application/json');
  return res.end(JSON.stringify(body));
}

module.exports = async function reminders(req, res) {
  const ok = authorised(req);
  if (ok === null) return send(res, 503, { ok: false, error: 'not set up yet' });
  if (!ok) return send(res, 401, { ok: false });
  let deps = null;
  try {
    deps = dependencies();
  } catch (e) {
    console.error('could not start', e && e.message);
  }
  if (!deps) return send(res, 503, { ok: false, error: 'not set up yet' });
  try {
    const out = await runReminders({ db: deps.db, messaging: deps.messaging, log: deps.log });
    return send(res, 200, { ok: true, ...out });
  } catch (e) {
    console.error('pledge reminders failed', e && e.message);
    return send(res, 500, { ok: false, error: 'could not send' });
  }
};
