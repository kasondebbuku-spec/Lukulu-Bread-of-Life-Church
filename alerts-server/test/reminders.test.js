'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { runReminders, paidTowards, localDay } = require('../lib/reminders');

// 6 December 2026, 06:00 in Zambia (04:00 UTC).
const NOW = Date.parse('2026-12-06T04:00:00Z');
const DAY = 86400000;
/** A date `n` days from today, at the midnight the app stores (Zambia time). */
const inDays = (n) => new Date(Date.parse('2026-12-05T22:00:00Z') + n * DAY);
const ts = (d) => ({ toDate: () => d, toMillis: () => d.getTime() });

function fakeDb(data) {
  const sentNotes = [];
  const db = {
    data,
    collection(name) {
      const rows = () => Object.entries(data[name] || {}).map(([id, d]) => ({ id, data: () => d }));
      const query = (filters) => ({
        where: (field, op, value) => query([...filters, [field, op, value]]),
        async get() {
          const match = (row) => filters.every(([f, op, v]) => {
            let x = row.data()[f];
            if (x && typeof x.toDate === 'function') x = x.toDate();
            if (op === '==') return x === v;
            if (op === '>=') return x >= v;
            if (op === '<=') return x <= v;
            if (op === 'in') return v.includes(x);
            throw new Error(`op ${op}`);
          });
          const docs = rows().filter(match).map((r) => ({ ...r, ref: { delete: async () => { delete data[name][r.id]; } } }));
          return { docs, forEach: (fn) => docs.forEach(fn) };
        },
      });
      return {
        ...query([]),
        doc: (id) => ({
          async create(value) {
            data[name] = data[name] || {};
            if (data[name][id]) throw Object.assign(new Error('exists'), { code: 6 });
            data[name][id] = value;
          },
          async update(value) { Object.assign(data[name][id], value); },
          async delete() { delete data[name][id]; },
        }),
      };
    },
  };
  const messaging = {
    async sendEachForMulticast(m) {
      sentNotes.push(m);
      return { successCount: m.tokens.length, responses: m.tokens.map(() => ({ success: true })) };
    },
  };
  return { db, messaging, sentNotes };
}

const pledge = (over = {}) => ({
  userId: 'ruth', memberName: 'Ruth Banda', amount: 500, status: 'open',
  madeOn: ts(inDays(-20)), dueDate: ts(inDays(3)), ...over,
});
const gift = (amount, over = {}) => ({
  memberUserId: 'ruth', category: 'pledge', currency: 'ZMW', amount, date: ts(inDays(-5)), ...over,
});
const base = (extra = {}) => ({
  pledges: { p1: pledge() },
  giving: {},
  push_tokens: { 'phone-ruth': { uid: 'ruth' }, 'phone-other': { uid: 'other' } },
  push_sent: {},
  ...extra,
});

test('a pledge due in 3 days is reminded to its member only, without the amount', async () => {
  const { db, messaging, sentNotes } = fakeDb(base());
  const out = await runReminders({ db, messaging, now: NOW });
  assert.equal(out.reminded, 1);
  assert.deepEqual(sentNotes[0].tokens, ['phone-ruth']);
  assert.equal(sentNotes[0].notification.title, 'Pledge due soon');
  assert.match(sentNotes[0].notification.body, /due in 3 days \(9 Dec 2026\)/);
  assert.doesNotMatch(JSON.stringify(sentNotes[0].notification), /500|ZMW/);
});

test('a week ahead and three days ahead are each sent once', async () => {
  const { db, messaging, sentNotes } = fakeDb(base({ pledges: { p1: pledge({ dueDate: ts(inDays(7)) }) } }));
  await runReminders({ db, messaging, now: NOW });
  assert.match(sentNotes[0].notification.body, /in 7 days/);
  // The next morning, 6 days out is still the week stage: not told again.
  const next = Date.parse('2026-12-07T04:00:00Z');
  await runReminders({ db, messaging, now: next });
  assert.equal(sentNotes.length, 1, 'the week reminder is not repeated');
  // Three days out: the second reminder.
  await runReminders({ db, messaging, now: Date.parse('2026-12-10T04:00:00Z') });
  assert.equal(sentNotes.length, 2);
  assert.match(sentNotes[1].notification.body, /in 3 days/);
  // And never twice.
  await runReminders({ db, messaging, now: Date.parse('2026-12-11T04:00:00Z') });
  assert.equal(sentNotes.length, 2);
});

test('the whole job runs once a day, however often it is asked for', async () => {
  const { db, messaging, sentNotes } = fakeDb(base());
  await runReminders({ db, messaging, now: NOW });
  assert.equal((await runReminders({ db, messaging, now: NOW + 3600000 })).already, true);
  assert.equal(sentNotes.length, 1);
});

test('a pledge already given in full is not reminded', async () => {
  const { db, messaging, sentNotes } = fakeDb(base({ giving: { g1: gift(300), g2: gift(200) } }));
  assert.equal((await runReminders({ db, messaging, now: NOW })).reminded, 0);
  assert.equal(sentNotes.length, 0);
});

test('a part-paid pledge is still reminded', async () => {
  const { db, messaging } = fakeDb(base({ giving: { g1: gift(300) } }));
  assert.equal((await runReminders({ db, messaging, now: NOW })).reminded, 1);
});

test('not reminded: cancelled, due today, far off, already late, or no account', async () => {
  const { db, messaging, sentNotes } = fakeDb(base({
    pledges: {
      cancelled: pledge({ status: 'cancelled' }),
      today: pledge({ dueDate: ts(inDays(0)) }),
      far: pledge({ dueDate: ts(inDays(8)) }),
      late: pledge({ dueDate: ts(inDays(-2)) }),
      guest: pledge({ userId: '' }),
    },
  }));
  assert.equal((await runReminders({ db, messaging, now: NOW })).reminded, 0);
  assert.equal(sentNotes.length, 0);
});

test('a member with no phone registered costs nothing and fails nothing', async () => {
  const { db, messaging, sentNotes } = fakeDb(base({ push_tokens: {} }));
  const out = await runReminders({ db, messaging, now: NOW });
  assert.deepEqual([out.reminded, out.sent, out.failed], [1, 0, 0]);
  assert.equal(sentNotes.length, 0);
});

test('giving counts like the app counts it', () => {
  const p = (id, amount, madeDays) => ({ id, amount, madeOn: ts(inDays(madeDays)) });
  const paid = paidTowards(
    [p('b', 400, -10), p('a', 500, -20)],
    [
      gift(600, { date: ts(inDays(-5)) }), // oldest pledge first: 500, the rest rolls on
      gift(999, { date: ts(inDays(-30)) }), // before either pledge existed
      gift(50, { currency: 'USD', date: ts(inDays(-5)) }), // not Kwacha
      gift(70, { category: 'tithe', date: ts(inDays(-5)) }), // not a pledge payment
    ],
  );
  assert.equal(paid.get('a'), 500);
  assert.equal(paid.get('b'), 100);
});

test('days are counted in the church\'s time zone', () => {
  // 23:30 UTC on the 5th is already the 6th in Zambia.
  assert.equal(localDay(new Date('2026-12-05T23:30:00Z')), localDay(new Date('2026-12-06T03:00:00Z')));
  assert.equal(localDay(new Date('2026-12-06T04:00:00Z')) + 1, localDay(new Date('2026-12-07T04:00:00Z')));
});

test('the daily address does nothing without the secret, and nothing for anyone else', async () => {
  const handler = require('../api/reminders');
  const call = async (headers) => {
    const res = { headers: {}, setHeader(k, v) { this.headers[k] = v; }, end(body) { this.body = body; return this; } };
    await handler({ headers }, res);
    return res.statusCode;
  };
  const before = process.env.CRON_SECRET;
  delete process.env.CRON_SECRET;
  assert.equal(await call({}), 503);
  process.env.CRON_SECRET = 'a-long-random-secret';
  assert.equal(await call({}), 401);
  assert.equal(await call({ authorization: 'Bearer wrong' }), 401);
  if (before === undefined) delete process.env.CRON_SECRET; else process.env.CRON_SECRET = before;
});
