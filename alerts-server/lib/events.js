'use strict';

// What each kind of alert needs before it is sent. The app only says "this kind
// of thing, this record". Everything else is read here from the database: that
// the record exists, that the person asking is the one who may announce it, that
// it has just happened, who is told and what the words are. So nobody can make
// the server send their own text, or choose who gets it.

const {
  hasAnyRole, isLeader, askedRoles, prayerShareRoles, rolesOf, LEADER_ROLES,
} = require('./recipients');
const msg = require('./messages');

/** How long after something happens an alert may still be asked for. */
const FRESH_MINUTES = 15;
/** Room for the database's clock and this server's to differ. */
const SKEW_MINUTES = 5;

const EVENT_ROLES = ['admin', 'secretariat', 'pastor'];
const FINANCE_READERS = ['finance', 'oversight', 'pastor', 'admin'];
const FORM_ENTRY_ROLES = ['finance', 'pastor', 'admin'];
/** The sign-off lines of a Sunday Income Form, as its field names start. */
const SIGN_LINES = ['preparedBy', 'checkedBy', 'collectedBy'];
/** Who may keep giving records (and so make or change anyone's pledge). */
const GIVING_ROLES = ['finance', 'admin'];

class Refused extends Error {
  constructor(status, reason) {
    super(reason);
    this.status = status;
  }
}

function millis(value) {
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  return NaN;
}

function mustBeFresh(value, now) {
  const age = now - millis(value);
  if (!(age <= FRESH_MINUTES * 60000 && age >= -SKEW_MINUTES * 60000)) {
    throw new Refused(409, 'too old to announce');
  }
}

function mustBe(condition) {
  if (!condition) throw new Refused(403, 'not yours to announce');
}

async function record(db, collection, id) {
  const snap = await db.collection(collection).doc(id).get();
  if (!snap.exists) throw new Refused(404, 'no such record');
  return snap.data();
}

/**
 * Each returns {once, who, message}: `once` names this alert, so it is never
 * sent twice; `who` is for selectRecipients.
 *
 * @type {Record<string, (c: {db: object, id: string, uid: string, caller: object|null, now: number}) => Promise<object>>}
 */
const EVENTS = {
  async new_report({ db, id, uid, now }) {
    const r = await record(db, 'ministry_reports', id);
    mustBe(r.authorUid === uid);
    mustBeFresh(r.createdAt, now);
    return {
      once: `new_report_${id}`,
      who: { roles: ['pastor', 'admin'], exclude: [uid] },
      message: msg.newReport(r),
    };
  },

  async report_reviewed({ db, id, uid, caller, now }) {
    const r = await record(db, 'ministry_reports', id);
    mustBe(hasAnyRole(caller, ['pastor', 'admin']) && r.status === 'reviewed');
    mustBeFresh(r.reviewedAt, now);
    return {
      once: `report_reviewed_${id}`,
      who: { uids: [r.authorUid], exclude: [uid] },
      message: msg.reportReviewed(r),
    };
  },

  // The record is the person's own profile.
  async approval_requested({ db, id, uid, now }) {
    mustBe(id === uid);
    const user = await record(db, 'users', id);
    const held = rolesOf(user);
    const roles = [...askedRoles(user)].filter((r) => !held.includes(r));
    const position = user.requestedPosition || null;
    mustBe(roles.length > 0 || position);
    return {
      // At most once an hour for each person: anyone can change their own
      // request, and that must not become a way to buzz the Admin all day.
      once: `approval_requested_${uid}_${Math.floor(now / 3600000)}`,
      who: { roles: ['admin'], exclude: [uid] },
      message: msg.approvalNeeded(user.name, { roles, position }),
    };
  },

  async income_form({ db, id, uid, caller, now }) {
    const f = await record(db, 'income_forms', id);
    mustBe(f.enteredByUid === uid && hasAnyRole(caller, FORM_ENTRY_ROLES));
    mustBeFresh(f.createdAt, now);
    return {
      once: `income_form_${id}`,
      who: { roles: FINANCE_READERS, exclude: [uid] },
      message: msg.incomeFormSaved(f),
    };
  },

  // The people linked to a form's sign-off lines who have not signed: after it
  // is saved, or after changed figures removed their signatures.
  async sign_request({ db, id, uid, caller, now }) {
    const f = await record(db, 'income_forms', id);
    mustBe(hasAnyRole(caller, FORM_ENTRY_ROLES));
    const when = f.updatedAt || f.createdAt;
    mustBeFresh(when, now);
    const waiting = SIGN_LINES
      .filter((line) => typeof f[`${line}Uid`] === 'string' && f[`${line}Uid`]
        && !(typeof f[`${line}Signature`] === 'string' && f[`${line}Signature`]))
      .map((line) => f[`${line}Uid`]);
    mustBe(waiting.length > 0);
    return {
      once: `sign_request_${id}_${millis(when)}`,
      who: { uids: [...new Set(waiting)], exclude: [uid] },
      message: msg.signRequest(f),
    };
  },

  // Finance recorded giving in a member's name: that member is told.
  async giving_recorded({ db, id, uid, caller, now }) {
    const g = await record(db, 'giving', id);
    mustBe(hasAnyRole(caller, GIVING_ROLES));
    mustBeFresh(g.createdAt, now);
    mustBe(typeof g.memberUserId === 'string' && g.memberUserId !== '');
    return {
      once: `giving_${id}`,
      who: { uids: [g.memberUserId], exclude: [uid] },
      message: msg.givingRecorded(g),
    };
  },

  // A form whose figures were changed, so its signatures were removed.
  async income_form_changed({ db, id, uid, caller, now }) {
    const f = await record(db, 'income_forms', id);
    mustBe(hasAnyRole(caller, FORM_ENTRY_ROLES));
    mustBeFresh(f.updatedAt, now);
    const unsigned = SIGN_LINES.filter((line) =>
      typeof f[line] === 'string' && f[line]
      && !(typeof f[`${line}Signature`] === 'string' && f[`${line}Signature`]));
    mustBe(unsigned.length > 0);
    return {
      once: `income_form_changed_${id}_${millis(f.updatedAt)}`,
      who: { roles: FINANCE_READERS, exclude: [uid] },
      message: msg.incomeFormChanged(f, caller.name),
    };
  },

  // A member's own pledge, or one Finance entered for someone.
  async pledge_made({ db, id, uid, caller, now }) {
    const p = await record(db, 'pledges', id);
    mustBe(p.userId === uid || hasAnyRole(caller, GIVING_ROLES));
    mustBeFresh(p.createdAt, now);
    return {
      once: `pledge_made_${id}`,
      who: { roles: FINANCE_READERS, exclude: [uid] },
      message: msg.pledgeMade(p),
    };
  },

  // A pledge's amount, due date or note changed, or it was cancelled.
  async pledge_changed({ db, id, uid, caller, now }) {
    const p = await record(db, 'pledges', id);
    mustBe(p.userId === uid || hasAnyRole(caller, GIVING_ROLES));
    mustBeFresh(p.updatedAt, now);
    return {
      once: `pledge_changed_${id}_${millis(p.updatedAt)}`,
      who: { roles: FINANCE_READERS, exclude: [uid] },
      message: msg.pledgeChanged(p, p.userId === uid ? '' : caller.name),
    };
  },

  async announcement({ db, id, uid, caller, now }) {
    const a = await record(db, 'announcements', id);
    mustBe(hasAnyRole(caller, LEADER_ROLES));
    mustBeFresh(a.createdAt, now);
    const audience = a.targetAudience === 'leaders'
      ? { roles: LEADER_ROLES } : { everyone: true };
    return {
      once: `announcement_${id}`,
      who: { ...audience, exclude: [uid] },
      message: msg.announcement(a),
    };
  },

  async event({ db, id, uid, caller, now }) {
    const e = await record(db, 'events', id);
    // Any leader may post an event, and only the one who added it asks for the alert.
    mustBe(isLeader(caller) && (!e.createdByUid || e.createdByUid === uid));
    mustBeFresh(e.createdAt, now);
    return {
      once: `event_${id}`,
      who: { everyone: true, exclude: [uid] },
      message: msg.newEvent(e),
    };
  },

  async prayer_shared({ db, id, uid, caller, now }) {
    const p = await record(db, 'prayer_requests', id);
    const roles = prayerShareRoles(p.sharedWith);
    mustBe(hasAnyRole(caller, ['pastor']) && p.mayShare === true && roles.length > 0);
    mustBeFresh(p.sharedAt, now);
    return {
      // Sharing again with another group is news to that group.
      once: `prayer_shared_${id}_${p.sharedWith}_${millis(p.sharedAt)}`,
      who: { roles, exclude: [p.userId, uid] },
      message: msg.prayerShared(),
    };
  },
};

module.exports = { EVENTS, Refused, FRESH_MINUTES };
