'use strict';

// The daily job: tell members whose pledge is not yet given that it falls due
// soon. It runs once a day (see vercel.json), a week and three days ahead, and
// sends each reminder once. It mirrors how the app works out what has been
// given (lib/models/pledge.dart, pledgeProgress), so nobody is told to pay what
// they have already paid.

const { deliver } = require('./send');
const msg = require('./messages');

const TIME_ZONE = 'Africa/Lusaka';
const SENT = 'push_sent';
const DAY = 86400000;
/** From this many days ahead the reminder is the "week" one; below it, the "three days" one. */
const WEEK_FROM = 4;
const LEAD_DAYS = 7;

function toDate(value) {
  let d = value;
  if (d && typeof d.toDate === 'function') d = d.toDate();
  return d instanceof Date ? d : new Date(d);
}

const millisOf = (value) => toDate(value).getTime();

/** The calendar day (in the church's time zone) as a whole number of days. */
function localDay(value) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: TIME_ZONE, year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(toDate(value));
  const n = (type) => Number(parts.find((p) => p.type === type).value);
  return Math.floor(Date.UTC(n('year'), n('month') - 1, n('day')) / DAY);
}

/**
 * How much of each open pledge has been given: Kwacha giving in the Pledge
 * category, in the member's name, dated on or after the day the pledge was made.
 * Payments go to the oldest pledge first, and any surplus rolls on to the next.
 * @returns {Map<string, number>} pledge id -> amount given towards it
 */
function paidTowards(openPledges, gifts) {
  const open = [...openPledges].sort((a, b) => {
    const c = localDay(a.madeOn) - localDay(b.madeOn);
    if (c !== 0) return c;
    return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });
  const owed = new Map(open.map((p) => [p.id, p.amount]));
  const paid = new Map();
  const mine = gifts
    .filter((g) => g.category === 'pledge' && g.currency === 'ZMW' && typeof g.amount === 'number')
    .sort((a, b) => millisOf(a.date) - millisOf(b.date));
  for (const g of mine) {
    let left = g.amount;
    for (const p of open) {
      if (left <= 0) break;
      if (localDay(g.date) < localDay(p.madeOn)) continue; // before this pledge existed
      const need = owed.get(p.id);
      if (need <= 0) continue;
      const take = Math.min(left, need);
      owed.set(p.id, need - take);
      paid.set(p.id, (paid.get(p.id) || 0) + take);
      left -= take;
    }
  }
  return paid;
}

/** Claims a name so it is done once; returns the record, or null if already done. */
async function claim(db, name, now) {
  const ref = db.collection(SENT).doc(name);
  try {
    await ref.create({ by: 'reminders', at: new Date(now) });
  } catch (e) {
    if (e && (e.code === 6 || e.code === 'already-exists')) return null;
    throw e;
  }
  return ref;
}

/**
 * @param {{db: object, messaging: object, now?: number, log?: (line: string) => void}} deps
 */
async function runReminders({ db, messaging, now = Date.now(), log = () => {} }) {
  const today = localDay(now);
  const stamp = new Date(today * DAY).toISOString().slice(0, 10);
  // The whole job runs once a day, however often it is asked for.
  const run = await claim(db, `pledge_reminders_${stamp}`, now);
  if (!run) return { already: true };

  let failed = 0;
  let sent = 0;
  let reminded = 0;
  try {
    // A margin either side; the exact day is worked out in the church's time zone.
    const snap = await db.collection('pledges')
      .where('dueDate', '>=', new Date(now - 2 * DAY))
      .where('dueDate', '<=', new Date(now + (LEAD_DAYS + 2) * DAY))
      .get();
    const soon = snap.docs
      .map((d) => ({ id: d.id, ...d.data() }))
      .filter((p) => p.status === 'open' && typeof p.userId === 'string' && p.userId
        && typeof p.amount === 'number')
      .map((p) => ({ p, daysLeft: localDay(p.dueDate) - today }))
      .filter((x) => x.daysLeft >= 1 && x.daysLeft <= LEAD_DAYS);

    const byUser = new Map();
    for (const x of soon) {
      if (!byUser.has(x.p.userId)) byUser.set(x.p.userId, []);
      byUser.get(x.p.userId).push(x);
    }

    for (const [uid, items] of byUser) {
      try {
        const all = (await db.collection('pledges').where('userId', '==', uid).get()).docs
          .map((d) => ({ id: d.id, ...d.data() }))
          .filter((p) => p.status === 'open' && typeof p.amount === 'number');
        const gifts = (await db.collection('giving').where('memberUserId', '==', uid).get()).docs
          .map((d) => d.data());
        const paid = paidTowards(all, gifts);
        for (const { p, daysLeft } of items) {
          if (p.amount - (paid.get(p.id) || 0) <= 0.005) continue; // already given
          const stage = daysLeft >= WEEK_FROM ? 'week' : 'three';
          const marker = await claim(db, `pledge_due_${p.id}_${stage}`, now);
          if (!marker) continue;
          try {
            const result = await deliver({ db, messaging }, [uid], msg.pledgeDue(p, daysLeft));
            reminded += 1;
            sent += result.sent;
          } catch (e) {
            await marker.delete().catch(() => {});
            throw e;
          }
        }
      } catch (e) {
        failed += 1;
        log(`pledge reminder for one member failed: ${e && e.message}`);
      }
    }
  } catch (e) {
    await run.delete().catch(() => {});
    throw e;
  }
  // Counts only, so a quiet morning can be told from a broken one.
  await run.update({ reminded, sent, failed }).catch(() => {});
  if (failed > 0) await run.delete().catch(() => {});
  log(`pledge reminders: ${reminded} members, ${sent} devices, ${failed} failed`);
  return { reminded, sent, failed };
}

module.exports = { runReminders, paidTowards, localDay };
