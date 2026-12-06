'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { handle, APP_ORIGINS } = require('../lib/handler');

const NOW = Date.parse('2026-11-29T12:00:00Z');
const at = (minutesAgo) => ({
  toMillis: () => NOW - minutesAgo * 60000,
  toDate: () => new Date(NOW - minutesAgo * 60000),
});
const APP = APP_ORIGINS[0];

const PEOPLE = {
  pastor: { name: 'Pastor Zulu', roles: ['pastor'] },
  admin: { name: 'Admin', roles: ['admin'] },
  elder: { name: 'Elder Tembo', roles: ['elder'] },
  deacon: { name: 'Deacon Mwale', roles: ['deacon'] },
  finance: { name: 'Mary Finance', roles: ['finance'] },
  secretary: { name: 'Maureen', roles: ['secretariat'] },
  choir: { name: 'Mary Phiri', role: 'member' },
  member: { name: 'Ruth Banda', role: 'member' },
};

/** A small stand-in for the parts of Firestore the server uses. */
function fakeDb(extra = {}, { failUsersList = false } = {}) {
  const data = { users: { ...PEOPLE }, push_sent: {}, ...extra };
  const tokens = Object.keys(PEOPLE).map((uid) => ({ token: `phone-${uid}`, uid }));
  const snapshot = (docs) => ({ docs, forEach: (f) => docs.forEach(f) });
  const db = {
    data,
    failUsersList,
    collection(name) {
      return {
        doc: (id) => ({
          async get() {
            const d = (data[name] || {})[id];
            return { exists: d !== undefined, data: () => d };
          },
          async create(value) {
            data[name] = data[name] || {};
            if (data[name][id]) throw Object.assign(new Error('exists'), { code: 6 });
            data[name][id] = value;
          },
          async update(value) { Object.assign(data[name][id], value); },
          async delete() { delete data[name][id]; },
        }),
        async get() {
          if (db.failUsersList) throw new Error('database unavailable');
          return snapshot(Object.entries(data[name] || {})
            .map(([id, d]) => ({ id, data: () => d })));
        },
        where: (_, __, uids) => ({
          async get() {
            return snapshot(tokens.filter((t) => uids.includes(t.uid))
              .map((t) => ({ id: t.token, ref: { delete: async () => {} } })));
          },
        }),
      };
    },
  };
  return db;
}

function setup(extra, options) {
  const sent = [];
  const lines = [];
  const db = fakeDb(extra, options);
  const deps = {
    db,
    messaging: {
      async sendEachForMulticast(p) {
        sent.push(p);
        return { successCount: p.tokens.length, responses: p.tokens.map(() => ({ success: true })) };
      },
    },
    // The stand-in token is just "token-<uid>".
    async verifyIdToken(t) {
      if (!t.startsWith('token-')) throw new Error('bad token');
      return { uid: t.slice(6) };
    },
    now: () => NOW,
    log: (l) => lines.push(l),
  };
  const told = () => sent.flatMap((s) => s.tokens).map((t) => t.slice(6)).sort();
  return { db, deps, sent, told, lines };
}

const ask = (deps, uid, type, id, over = {}) => handle(
  { method: 'POST', origin: APP, authorization: `Bearer token-${uid}`, body: { type, id }, ...over },
  deps,
);

test('opening the address says whether the server is set up', async () => {
  assert.deepEqual((await handle({ method: 'GET' }, null)).body, { ok: true, configured: false });
  assert.deepEqual((await handle({ method: 'GET' }, setup().deps)).body, { ok: true, configured: true });
});

test('without its key it says so and does nothing', async () => {
  assert.equal((await ask(null, 'pastor', 'event', 'e1')).status, 503);
});

test('the browser is allowed to call from the app, and from nowhere else', async () => {
  const { deps } = setup();
  const ok = await handle({ method: 'OPTIONS', origin: APP }, deps);
  assert.equal(ok.status, 204);
  assert.equal(ok.headers['Access-Control-Allow-Origin'], APP);
  assert.match(ok.headers['Access-Control-Allow-Headers'], /Authorization/);
  const other = await handle({ method: 'OPTIONS', origin: 'https://evil.example' }, deps);
  assert.equal(other.status, 403);
  assert.equal(other.headers['Access-Control-Allow-Origin'], undefined);
});

test('nothing is sent without a real sign-in', async () => {
  const { deps, sent } = setup({ events: { e1: { title: 'Picnic', createdAt: at(1) } } });
  for (const authorization of [undefined, '', 'Bearer nonsense', 'token-pastor']) {
    const res = await ask(deps, 'pastor', 'event', 'e1', { authorization });
    assert.equal(res.status, 401, String(authorization));
  }
  assert.equal((await ask(deps, 'stranger', 'event', 'e1')).status, 403);
  assert.equal(sent.length, 0);
});

test('only known kinds and plain record ids are accepted', async () => {
  const { deps, sent } = setup();
  for (const body of [
    undefined, 'x', {}, { type: 'event' }, { type: 'nope', id: 'a' },
    { type: 'toString', id: 'a' }, { type: 'event', id: '' }, { type: 'event', id: 'a/b/c' },
    { type: 'event', id: '../users' }, { type: 'event', id: 'x'.repeat(200) }, { type: 'event', id: 5 },
  ]) {
    assert.equal((await ask(deps, 'pastor', 'event', 'e1', { body })).status, 400, JSON.stringify(body));
  }
  assert.equal((await ask(deps, 'pastor', 'event', 'missing')).status, 404);
  assert.equal(sent.length, 0);
});

test('an announcement goes to everyone but its poster, in the database\'s words', async () => {
  const { deps, told, sent } = setup({
    announcements: { a1: { title: 'Service moved', content: 'Now at 10', targetAudience: 'all', createdAt: at(1) } },
  });
  const res = await ask(deps, 'secretary', 'announcement', 'a1', {
    // Anything else the app sends is ignored.
    body: { type: 'announcement', id: 'a1', title: 'FAKE', uids: ['member'] },
  });
  assert.deepEqual(res.body, { ok: true });
  assert.deepEqual(told(), Object.keys(PEOPLE).filter((u) => u !== 'secretary').sort());
  assert.deepEqual(sent[0].notification, { title: 'Service moved', body: 'Now at 10' });
});

test('a leaders-only announcement reaches leaders only', async () => {
  const { deps, told } = setup({
    announcements: { a1: { title: 'Meet', content: 'x', targetAudience: 'leaders', createdAt: at(1) } },
  });
  await ask(deps, 'secretary', 'announcement', 'a1');
  assert.deepEqual(told(), ['admin', 'deacon', 'elder', 'pastor']);
});

test('the same alert is sent only once', async () => {
  const { deps, sent } = setup({ events: { e1: { title: 'Picnic', date: at(0), createdAt: at(1) } } });
  assert.deepEqual((await ask(deps, 'secretary', 'event', 'e1')).body, { ok: true });
  assert.deepEqual((await ask(deps, 'pastor', 'event', 'e1')).body, { ok: true, already: true });
  assert.equal(sent.length, 1);
});

test('an old record, or one with no time on it, is not announced', async () => {
  const { deps, sent } = setup({
    events: { old: { title: 'a', createdAt: at(16) }, none: { title: 'b' }, future: { title: 'c', createdAt: at(-30) } },
  });
  for (const id of ['old', 'none', 'future']) {
    assert.equal((await ask(deps, 'secretary', 'event', id)).status, 409, id);
  }
  assert.equal(sent.length, 0);
});

test('only those allowed to post can have a post announced', async () => {
  const { deps, sent } = setup({
    announcements: { a1: { title: 't', content: 'c', targetAudience: 'all', createdAt: at(1) } },
    events: { e1: { title: 't', createdAt: at(1) } },
  });
  // Announcements: leadership only. Events: any leader, but never a plain member.
  for (const uid of ['member', 'finance']) {
    assert.equal((await ask(deps, uid, 'announcement', 'a1')).status, 403, uid);
  }
  assert.equal((await ask(deps, 'member', 'event', 'e1')).status, 403);
  assert.equal(sent.length, 0);
});

test('a ministry report: its author tells the Pastor and Admin; the review tells the author', async () => {
  const report = { ministry: 'Choir', authorUid: 'choir', authorName: 'Mary', summary: 'Good', createdAt: at(1), status: 'sent' };
  const a = setup({ ministry_reports: { r1: report } });
  assert.equal((await ask(a.deps, 'member', 'new_report', 'r1')).status, 403);
  await ask(a.deps, 'choir', 'new_report', 'r1');
  assert.deepEqual(a.told(), ['admin', 'pastor']);

  // Not reviewed yet.
  assert.equal((await ask(a.deps, 'pastor', 'report_reviewed', 'r1')).status, 403);

  const b = setup({ ministry_reports: { r1: { ...report, status: 'reviewed', reviewedAt: at(1), createdAt: at(5000) } } });
  assert.equal((await ask(b.deps, 'choir', 'report_reviewed', 'r1')).status, 403);
  await ask(b.deps, 'pastor', 'report_reviewed', 'r1');
  assert.deepEqual(b.told(), ['choir']);
});

test('an income form: only by the person who entered it, and never with an amount', async () => {
  const { deps, told, sent } = setup({
    income_forms: { f1: { date: at(0), service: 'morning', enteredBy: 'Mary Finance', enteredByUid: 'finance', createdAt: at(1), total: 98765 } },
  });
  assert.equal((await ask(deps, 'pastor', 'income_form', 'f1')).status, 403);
  await ask(deps, 'finance', 'income_form', 'f1');
  assert.deepEqual(told(), ['admin', 'pastor']);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /98765|ZMW/);
});

test('a form to sign: only its linked signers who have not signed, never an amount', async () => {
  const form = {
    date: at(0), service: 'morning', createdAt: at(1), total: 98765,
    preparedByUid: 'finance', preparedBySignature: 'SIG',
    checkedByUid: 'deacon', collectedByUid: 'member',
  };
  const { deps, told, sent } = setup({ income_forms: { f1: form } });
  // Only someone who fills in forms may ask.
  assert.equal((await ask(deps, 'deacon', 'sign_request', 'f1')).status, 403);
  await ask(deps, 'finance', 'sign_request', 'f1');
  assert.deepEqual(told(), ['deacon', 'member']);
  assert.match(sent[0].notification.title, /to sign/);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /98765|ZMW/);
  // The same save is not announced twice.
  assert.equal((await ask(deps, 'finance', 'sign_request', 'f1')).body.already, true);
});

test('a form to sign: changed figures ask again, everyone signed asks nobody', async () => {
  const { deps, db, told } = setup({
    income_forms: {
      done: { date: at(0), service: 'evening', createdAt: at(1), checkedByUid: 'deacon', checkedBySignature: 'SIG' },
      old: { date: at(0), service: 'morning', createdAt: at(60), checkedByUid: 'deacon' },
    },
  });
  assert.equal((await ask(deps, 'finance', 'sign_request', 'done')).status, 403);
  assert.equal((await ask(deps, 'finance', 'sign_request', 'old')).status, 409);
  // Edited just now (the signature was removed): asked again.
  db.data.income_forms.old.updatedAt = at(1);
  await ask(deps, 'pastor', 'sign_request', 'old');
  assert.deepEqual(told(), ['deacon']);
});

test('a changed income form tells the finance group who changed it, never an amount', async () => {
  const form = {
    date: at(0), service: 'morning', createdAt: at(300), updatedAt: at(1), total: 98765,
    preparedBy: 'Mary Finance', checkedBy: 'Ruth Banda', checkedBySignature: '',
  };
  const { deps, told, sent } = setup({ income_forms: { f1: form } });
  assert.equal((await ask(deps, 'deacon', 'income_form_changed', 'f1')).status, 403);
  await ask(deps, 'finance', 'income_form_changed', 'f1');
  assert.deepEqual(told(), ['admin', 'pastor']);
  assert.match(sent[0].notification.body, /changed by Mary Finance.*signed again/);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /98765|ZMW/);
});

test('a changed income form that is still fully signed is not announced', async () => {
  const form = {
    date: at(0), service: 'morning', updatedAt: at(1),
    preparedBy: 'Mary Finance', preparedBySignature: 'SIG',
  };
  const { deps, sent } = setup({ income_forms: { f1: form } });
  assert.equal((await ask(deps, 'finance', 'income_form_changed', 'f1')).status, 403);
  assert.equal(sent.length, 0);
});

test('a new pledge tells the finance group, never the amount', async () => {
  const pledge = { userId: 'member', memberName: 'Ruth Banda', amount: 4321, dueDate: at(-60 * 24 * 20), status: 'open', createdAt: at(1) };
  const { deps, told, sent } = setup({ pledges: { p1: pledge } });
  // Only the member themselves, or Finance or the Admin.
  assert.equal((await ask(deps, 'elder', 'pledge_made', 'p1')).status, 403);
  await ask(deps, 'member', 'pledge_made', 'p1');
  assert.deepEqual(told(), ['admin', 'finance', 'pastor']);
  assert.equal(sent[0].notification.title, 'New pledge');
  assert.match(sent[0].notification.body, /^Ruth Banda · due /);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /4321|ZMW/);
});

test('a pledge changed or cancelled says which, and who did it if not the member', async () => {
  const pledge = { userId: 'member', memberName: 'Ruth Banda', amount: 4321, dueDate: at(0), status: 'cancelled', createdAt: at(600), updatedAt: at(1) };
  const { deps, db, told, sent } = setup({ pledges: { p1: pledge } });
  await ask(deps, 'member', 'pledge_changed', 'p1');
  assert.equal(sent[0].notification.title, 'Pledge cancelled');
  assert.doesNotMatch(sent[0].notification.body, /, by /);
  assert.deepEqual(told(), ['admin', 'finance', 'pastor']);
  // Finance changing it, later: named, and Finance is not told about itself.
  db.data.pledges.p1 = { ...pledge, status: 'open', updatedAt: at(0) };
  await ask(deps, 'finance', 'pledge_changed', 'p1');
  assert.equal(sent[sent.length - 1].notification.title, 'Pledge changed');
  assert.match(sent[sent.length - 1].notification.body, /, by Mary Finance$/);
  // Too long ago to announce.
  db.data.pledges.p1 = { ...pledge, updatedAt: at(60) };
  assert.equal((await ask(deps, 'member', 'pledge_changed', 'p1')).status, 409);
});

test('what happened is written beside the alert, never the words or the people', async () => {
  const { deps, db } = setup({
    income_forms: { f1: { date: at(0), service: 'morning', enteredBy: 'Mary Finance', enteredByUid: 'finance', createdAt: at(1) } },
  });
  await ask(deps, 'finance', 'income_form', 'f1');
  const note = db.data.push_sent.income_form_f1;
  assert.deepEqual([note.people, note.devices, note.sent, note.removed, note.errors], [2, 2, 2, 0, []]);
  assert.deepEqual(Object.keys(note).sort(), ['at', 'by', 'devices', 'errors', 'people', 'removed', 'sent']);
});

test('giving recorded in a member\'s name tells that member, never the amount', async () => {
  const giving = { memberUserId: 'member', memberName: 'Ruth Banda', amount: 8765, currency: 'ZMW', category: 'tithe', date: at(0), createdAt: at(1) };
  const { deps, told, sent } = setup({ giving: { g1: giving } });
  // Only Finance or the Admin records giving.
  assert.equal((await ask(deps, 'elder', 'giving_recorded', 'g1')).status, 403);
  await ask(deps, 'finance', 'giving_recorded', 'g1');
  assert.deepEqual(told(), ['member']);
  assert.equal(sent[0].notification.title, 'Your giving was recorded');
  assert.match(sent[0].notification.body, /^Tithe · /);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /8765|ZMW/);
  assert.equal((await ask(deps, 'finance', 'giving_recorded', 'g1')).body.already, true);
});

test('giving with no member linked, or recorded long ago, tells nobody', async () => {
  const { deps, sent } = setup({
    giving: {
      pooled: { memberName: 'Sunday offering', amount: 1, category: 'offering', date: at(0), createdAt: at(1) },
      old: { memberUserId: 'member', amount: 1, category: 'tithe', date: at(0), createdAt: at(120) },
    },
  });
  assert.equal((await ask(deps, 'finance', 'giving_recorded', 'pooled')).status, 403);
  assert.equal((await ask(deps, 'finance', 'giving_recorded', 'old')).status, 409);
  assert.equal(sent.length, 0);
});

test('a saved income form tells the finance group to check the financial standing', async () => {
  const { deps, sent } = setup({
    income_forms: { f1: { date: at(0), service: 'morning', enteredBy: 'Mary Finance', enteredByUid: 'finance', createdAt: at(1) } },
  });
  await ask(deps, 'finance', 'income_form', 'f1');
  assert.match(sent[0].notification.body, /check the financial standing/);
});

test('any leader\'s event tells everyone, but only the leader who added it can ask', async () => {
  const event = { title: 'Prayer night', date: at(0), location: 'Hall', createdAt: at(1), createdByUid: 'deacon' };
  const { deps, told } = setup({ events: { e1: event } });
  assert.equal((await ask(deps, 'member', 'event', 'e1')).status, 403, 'a plain member');
  assert.equal((await ask(deps, 'elder', 'event', 'e1')).status, 403, 'a leader who did not add it');
  await ask(deps, 'deacon', 'event', 'e1');
  assert.ok(told().includes('member') && told().includes('elder') && !told().includes('deacon'));
});

test('an event with no adder recorded, or a leader by ministry position alone', async () => {
  const { deps, db } = setup({
    events: { old: { title: 'Old', date: at(0), createdAt: at(1) }, choir: { title: 'Choir', date: at(0), createdAt: at(1), createdByUid: 'singer' } },
  });
  db.data.users.singer = { name: 'Grace', role: 'member', positions: { choir: { ministry: 'Choir', title: 'Leader' } } };
  assert.equal((await ask(deps, 'elder', 'event', 'old')).status, 200);
  assert.equal((await ask(deps, 'singer', 'event', 'choir')).status, 200);
});

test('asking for a role tells the Admin, at most once an hour', async () => {
  const { deps, db, told, sent } = setup();
  db.data.users.member = { name: 'Ruth Banda', role: 'member', requestedRoles: ['elder'] };
  assert.equal((await ask(deps, 'pastor', 'approval_requested', 'member')).status, 403);
  await ask(deps, 'member', 'approval_requested', 'member');
  assert.deepEqual(told(), ['admin']);
  assert.match(sent[0].notification.body, /Ruth Banda asked to be Elder/);
  assert.equal((await ask(deps, 'member', 'approval_requested', 'member')).body.already, true);
});

test('someone with nothing waiting cannot buzz the Admin', async () => {
  const { deps, db, sent } = setup();
  assert.equal((await ask(deps, 'member', 'approval_requested', 'member')).status, 403);
  // Already held, so nothing is waiting.
  db.data.users.elder = { name: 'E', roles: ['elder'], requestedRoles: ['elder'] };
  assert.equal((await ask(deps, 'elder', 'approval_requested', 'elder')).status, 403);
  assert.equal(sent.length, 0);
});

test('a shared prayer tells only that group, without saying what or whose', async () => {
  const prayer = { userId: 'member', userName: 'Ruth Banda', request: 'Private words', mayShare: true, sharedWith: 'elders', sharedAt: at(1) };
  const { deps, db, told, sent } = setup({ prayer_requests: { q1: prayer } });
  assert.equal((await ask(deps, 'elder', 'prayer_shared', 'q1')).status, 403);
  await ask(deps, 'pastor', 'prayer_shared', 'q1');
  assert.deepEqual(told(), ['elder']);
  assert.doesNotMatch(JSON.stringify(sent[0].notification), /Private|Ruth/);

  // Sharing with a wider group afterwards is news to them.
  db.data.prayer_requests.q1 = { ...prayer, sharedWith: 'leaders', sharedAt: at(0) };
  assert.deepEqual((await ask(deps, 'pastor', 'prayer_shared', 'q1')).body, { ok: true });
  assert.equal(sent.length, 2);
});

test('a prayer that may not be shared is never announced', async () => {
  const { deps, sent } = setup({
    prayer_requests: {
      q1: { userId: 'member', mayShare: false, sharedWith: 'elders', sharedAt: at(1) },
      q2: { userId: 'member', mayShare: true },
    },
  });
  for (const id of ['q1', 'q2']) {
    assert.equal((await ask(deps, 'pastor', 'prayer_shared', id)).status, 403);
  }
  assert.equal(sent.length, 0);
});

test('if sending fails, it can be asked for again, and no details leak', async () => {
  const { deps, db, sent, lines } = setup(
    { events: { e1: { title: 't', createdAt: at(1) } } }, { failUsersList: true });
  const res = await ask(deps, 'secretary', 'event', 'e1');
  assert.equal(res.status, 500);
  assert.deepEqual(res.body, { ok: false, error: 'could not send' });
  assert.deepEqual(db.data.push_sent, {});
  db.failUsersList = false;
  assert.deepEqual((await ask(deps, 'secretary', 'event', 'e1')).body, { ok: true });
  assert.equal(sent.length, 1);
  assert.ok(lines.some((l) => l.includes('database unavailable')));
});
