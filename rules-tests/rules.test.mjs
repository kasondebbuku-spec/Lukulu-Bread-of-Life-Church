import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import { readFileSync } from 'fs';
import {
  doc, getDoc, setDoc, updateDoc, deleteDoc,
  collection, getDocs, addDoc, query, where, writeBatch, deleteField, serverTimestamp, Timestamp,
} from 'firebase/firestore';

const PROJECT_ID = 'demo-church-access';

// Production has prayer-request sharing switched off (only the Pastor reads them).
// `PRAYER_SHARING=open npm test` flips that switch in a copy of the rules so the
// sharing logic, which is built but dormant, stays tested.
const OPEN = process.env.PRAYER_SHARING === 'open';
function rulesText() {
  let text = readFileSync('../firestore.rules', 'utf8');
  if (OPEN) {
    const off = 'function prayerSharingOpen() { return false; }';
    if (!text.includes(off)) throw new Error('prayerSharingOpen switch not found in firestore.rules');
    text = text.replace(off, 'function prayerSharingOpen() { return true; }');
  }
  return text;
}

let testEnv;
let passed = 0;
let failed = 0;

async function check(label, fn) {
  try {
    await fn();
    console.log(`  ✅ ${label}`);
    passed++;
  } catch (e) {
    console.log(`  ❌ ${label}`);
    console.log(`     ${e.message.split('\n')[0]}`);
    failed++;
  }
}

async function seedUser(uid, role) {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', uid), { role, email: `${uid}@test.com` });
  });
}

async function seedDoc(path, data) {
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), path), data);
  });
}

function ctxFor(uid) {
  return testEnv.authenticatedContext(uid, { email: `${uid}@test.com` }).firestore();
}

async function main() {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      rules: rulesText(),
      host: 'localhost',
      port: 8080,
    },
  });

  await seedUser('member1', 'member');
  await seedUser('elder1', 'elder');
  await seedUser('finance1', 'finance');
  await seedUser('secretariat1', 'secretariat');
  await seedUser('admin1', 'admin');
  await seedUser('hospitality1', 'hospitality');
  await seedUser('oversight1', 'oversight');
  await seedUser('pastor1', 'pastor');
  await seedDoc('users/combined1', { role: 'member', roles: ['elder', 'finance'] });
  await seedDoc('users/revoked1', { role: 'admin', roles: ['member'] });
  await seedDoc('giving/own1', { memberUserId: 'member1', memberName: 'Test', amount: 100 });
  await seedDoc('giving/other1', { memberUserId: 'finance1', memberName: 'Test', amount: 100 });
  await seedDoc('income_forms/f1', { service: 'sunday' });

  console.log('\n--- Personal giving and combined roles ---');
  await check('member CAN query only own linked contributions', () =>
    assertSucceeds(getDocs(query(collection(ctxFor('member1'), 'giving'), where('memberUserId', '==', 'member1')))));
  await check('member CANNOT read another contribution with the same name', () =>
    assertFails(getDoc(doc(ctxFor('member1'), 'giving/other1'))));
  await check('member CANNOT edit own contribution', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'giving/own1'), { amount: 900 })));
  await check('member CANNOT claim another contribution', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'giving/other1'), { memberUserId: 'member1' })));
  await check('anonymous CANNOT read linked contribution', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'giving/own1'))));
  await check('oversight CAN read financial records', () =>
    assertSucceeds(getDocs(collection(ctxFor('oversight1'), 'giving'))));
  await check('oversight CAN read income forms', () =>
    assertSucceeds(getDoc(doc(ctxFor('oversight1'), 'income_forms/f1'))));
  await check('oversight CANNOT update giving', () =>
    assertFails(updateDoc(doc(ctxFor('oversight1'), 'giving/own1'), { amount: 900 })));
  await check('oversight CANNOT create income forms', () =>
    assertFails(setDoc(doc(ctxFor('oversight1'), 'income_forms/new'), { amount: 100 })));

  console.log('\n--- Pastor: read-only finances, directory and events ---');
  await check('pastor CAN read financial records', () =>
    assertSucceeds(getDocs(collection(ctxFor('pastor1'), 'giving'))));
  await check('pastor CAN read income forms', () =>
    assertSucceeds(getDoc(doc(ctxFor('pastor1'), 'income_forms/f1'))));
  await check('pastor CANNOT update giving', () =>
    assertFails(updateDoc(doc(ctxFor('pastor1'), 'giving/own1'), { amount: 900 })));
  await check('pastor CAN enter an income form (see the section below)', () =>
    assertSucceeds(setDoc(doc(ctxFor('pastor1'), 'income_forms/newp'), { amount: 100 })));
  await check('pastor CANNOT delete giving', () =>
    assertFails(deleteDoc(doc(ctxFor('pastor1'), 'giving/own1'))));
  await check('pastor CAN register a directory member', () =>
    assertSucceeds(setDoc(doc(ctxFor('pastor1'), 'members/by-pastor'), { name: 'Visitor' })));
  await check('pastor CAN create an event', () =>
    assertSucceeds(setDoc(doc(ctxFor('pastor1'), 'events/by-pastor'), { title: 'Service' })));
  await check('pastor CANNOT change other accounts\' roles', () =>
    assertFails(updateDoc(doc(ctxFor('pastor1'), 'users/member1'), { roles: ['admin'] })));
  await check('elder CAN create an event, saying it was theirs', () =>
    assertSucceeds(setDoc(doc(ctxFor('elder1'), 'events/by-elder'), { title: 'Service', createdByUid: 'elder1' })));
  await check('elder CANNOT create an event without saying who added it', () =>
    assertFails(setDoc(doc(ctxFor('elder1'), 'events/by-elder2'), { title: 'Service' })));
  await check('elder CANNOT register a directory member', () =>
    assertFails(setDoc(doc(ctxFor('elder1'), 'members/by-elder'), { name: 'Visitor' })));
  await check('hospitality CAN register a directory member', () =>
    assertSucceeds(setDoc(doc(ctxFor('hospitality1'), 'members/visitor'), { name: 'Visitor' })));
  await check('hospitality CANNOT read giving', () =>
    assertFails(getDocs(collection(ctxFor('hospitality1'), 'giving'))));
  await check('combined finance leader CAN read giving', () =>
    assertSucceeds(getDocs(collection(ctxFor('combined1'), 'giving'))));
  await check('combined finance leader CAN record attendance', () =>
    assertSucceeds(setDoc(doc(ctxFor('combined1'), 'attendance/combined'), { count: 10 })));
  await check('roles array revokes legacy admin', () =>
    assertFails(getDocs(collection(ctxFor('revoked1'), 'giving'))));
  await check('member CANNOT add roles array', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'), { roles: ['finance'] })));
  await check('member CANNOT sign up with elevated roles array', () =>
    assertFails(setDoc(doc(ctxFor('escalate1'), 'users/escalate1'), { role: 'member', email: 'escalate1@test.com', roles: ['finance'] })));
  await check('revoked user CANNOT remove roles to restore legacy admin', () =>
    assertFails(updateDoc(doc(ctxFor('revoked1'), 'users/revoked1'), { roles: deleteField() })));
  await check('finance CANNOT assign roles', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'users/member1'), { roles: ['finance'] })));
  await check('admin CAN assign multiple roles', () =>
    assertSucceeds(updateDoc(doc(ctxFor('admin1'), 'users/combined1'), { roles: ['elder', 'finance'] })));
  await check('admin CANNOT remove own admin access', () =>
    assertFails(updateDoc(doc(ctxFor('admin1'), 'users/admin1'), { roles: ['member'] })));
  await check('finance CANNOT link a service total to an individual', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'giving/aggregate'), { memberUserId: 'member1', denominationBreakdown: { '100': 2 }, amount: 200 })));
  await check('finance CANNOT link to a nonexistent account', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'giving/nonexistent'), { memberUserId: 'missing', amount: 100 })));
  await check('finance CAN save income form and attendance atomically', () => {
    const db = ctxFor('finance1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/batch-form'), { service: 'sunday' });
    batch.set(doc(db, 'attendance/batch-attendance'), { incomeFormId: 'batch-form', count: 10 });
    return assertSucceeds(batch.commit());
  });
  await check('finance CANNOT create arbitrary attendance', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'attendance/unrelated'), { count: 10 })));
  await check('member CANNOT change profile email to impersonate another account', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'), { email: 'finance1@test.com' })));

  await seedDoc('giving/g1', { memberName: 'Test', amount: 100, currency: 'ZMW' });
  await seedDoc('members/m1', { name: 'Test Member', email: 'x@x.com', phone: '000' });
  await seedDoc('attendance/a1', { date: new Date().toISOString(), count: 50, newVisitors: 2 });
  await seedDoc('announcements/pub1', { title: 'Public', content: 'hi', targetAudience: 'all' });
  await seedDoc('announcements/priv1', { title: 'Leaders', content: 'secret', targetAudience: 'leaders' });
  await seedDoc('prayer_requests/p1', { userId: 'member1', request: 'pray for me' }); // before the audience choice existed

  console.log('\n--- Giving (financial records) ---');
  await check('member CANNOT read giving', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'giving'))));
  await check('elder CANNOT read giving', () =>
    assertFails(getDocs(collection(ctxFor('elder1'), 'giving'))));
  await check('secretariat CANNOT read giving', () =>
    assertFails(getDocs(collection(ctxFor('secretariat1'), 'giving'))));
  await check('finance CAN read giving', () =>
    assertSucceeds(getDocs(collection(ctxFor('finance1'), 'giving'))));
  await check('admin CAN read giving', () =>
    assertSucceeds(getDocs(collection(ctxFor('admin1'), 'giving'))));
  await check('finance CAN add a giving record', () =>
    assertSucceeds(addDoc(collection(ctxFor('finance1'), 'giving'), { memberName: 'X', amount: 50 })));
  await check('member CANNOT add a giving record', () =>
    assertFails(addDoc(collection(ctxFor('member1'), 'giving'), { memberName: 'X', amount: 50 })));

  console.log('\n--- Members directory (PII) ---');
  await check('member CANNOT read members directory', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'members'))));
  await check('secretariat CAN read members directory', () =>
    assertSucceeds(getDocs(collection(ctxFor('secretariat1'), 'members'))));

  console.log('\n--- Removing signatures when the figures change ---');
  await seedDoc('income_forms/sig1', { checkedBySignature: 'AAA', preparedBySignature: 'BBB', collectedBySignature: 'CCC', checkedBy: 'X', recordsKeyedById: true });
  await seedDoc('income_forms/sig2', { checkedBySignature: 'AAA', recordsKeyedById: true });
  const clearSignatures = (who, id) => {
    const db = ctxFor(who);
    const batch = writeBatch(db);
    batch.set(doc(db, `income_forms/${id}`), {
      checkedBySignature: deleteField(), preparedBySignature: deleteField(), collectedBySignature: deleteField(),
      updatedAt: serverTimestamp(),
    }, { merge: true });
    batch.set(doc(db, `audit_log/clear-${who}-${id}`), {
      action: 'update', entity: 'income_form', entityId: id, summary: 's',
      detail: 'Signatures removed because the figures changed: Checked By',
      userId: who, userName: who, createdAt: serverTimestamp(),
    });
    return batch.commit();
  };
  await check('finance CAN remove the signatures, with its activity log entry', () =>
    assertSucceeds(clearSignatures('finance1', 'sig1')));
  await check('the signatures are really gone, and the rest of the form stays', async () => {
    const snap = await assertSucceeds(getDoc(doc(ctxFor('finance1'), 'income_forms/sig1')));
    const d = snap.data();
    if ('checkedBySignature' in d || 'preparedBySignature' in d || 'collectedBySignature' in d) throw new Error('a signature is still there');
    if (d.checkedBy !== 'X' || d.recordsKeyedById !== true) throw new Error('the rest of the form changed');
  });
  await check('pastor CAN remove the signatures, with its activity log entry', () =>
    assertSucceeds(clearSignatures('pastor1', 'sig2')));
  await check('oversight CANNOT remove signatures', () =>
    assertFails(clearSignatures('oversight1', 'sig2')));
  await check('member CANNOT remove signatures', () =>
    assertFails(clearSignatures('member1', 'sig2')));

  console.log('\n--- Signers linked to their app account ---');
  // member1 is Checked By and elder1 is Collected By; nobody signed yet.
  const linkedForm = {
    service: 'morning', men: 40, preparedBy: 'Mary Finance', checkedBy: 'Ruth Banda', collectedBy: 'Elder Tembo',
    preparedByUid: 'finance1', checkedByUid: 'member1', collectedByUid: 'elder1', recordsKeyedById: true,
  };
  await seedDoc('income_forms/ln1', linkedForm);
  await seedDoc('income_forms/ln2', { ...linkedForm, checkedBySignature: 'ALREADY' });
  await seedDoc('income_forms/ln3', { service: 'morning', recordsKeyedById: true });
  const signOwn = (who, id, line, extra = {}, withLog = true) => {
    const db = ctxFor(who);
    const batch = writeBatch(db);
    batch.update(doc(db, `income_forms/${id}`), { [`${line}Signature`]: 'SIG', updatedAt: serverTimestamp(), ...extra });
    if (withLog) {
      batch.set(doc(db, `audit_log/sign-${who}-${id}-${line}-${Object.keys(extra).join('')}`), {
        action: 'update', entity: 'income_form', entityId: id, summary: 's',
        detail: `${line} signed`, userId: who, userName: who, createdAt: serverTimestamp(),
      });
    }
    return batch.commit();
  };
  await check('a linked signer CAN open the form they are on', () =>
    assertSucceeds(getDoc(doc(ctxFor('member1'), 'income_forms/ln1'))));
  await check('a linked signer CANNOT open a form they are not on', () =>
    assertFails(getDoc(doc(ctxFor('member1'), 'income_forms/ln3'))));
  await check('someone not linked CANNOT open it', () =>
    assertFails(getDoc(doc(ctxFor('hospitality1'), 'income_forms/ln1'))));
  await check('a linked signer CAN list the forms where they are on a line', () =>
    assertSucceeds(getDocs(query(collection(ctxFor('member1'), 'income_forms'), where('checkedByUid', '==', 'member1')))));
  await check('a linked signer CANNOT list every form', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'income_forms'))));
  await check('a linked signer CANNOT list another person\'s forms', () =>
    assertFails(getDocs(query(collection(ctxFor('member1'), 'income_forms'), where('checkedByUid', '==', 'elder1')))));
  await check('a linked signer CANNOT add a signature to another line', () =>
    assertFails(signOwn('member1', 'ln1', 'collectedBy')));
  await check('a linked signer CANNOT change a figure while signing', () =>
    assertFails(signOwn('member1', 'ln1', 'checkedBy', { men: 99 })));
  await check('a linked signer CANNOT change their name while signing', () =>
    assertFails(signOwn('member1', 'ln1', 'checkedBy', { checkedBy: 'Someone Else' })));
  await check('a linked signer CANNOT unlink or move a line', () =>
    assertFails(signOwn('member1', 'ln1', 'checkedBy', { collectedByUid: 'member1' })));
  await check('a linked signer CANNOT sign over a signature already there', () =>
    assertFails(signOwn('member1', 'ln2', 'checkedBy')));
  await check('a linked signer CANNOT write a log entry without signing', () =>
    assertFails(setDoc(doc(ctxFor('member1'), 'audit_log/fake-member1'), {
      action: 'update', entity: 'income_form', entityId: 'ln1', summary: 's', detail: 'd',
      userId: 'member1', userName: 'm', createdAt: serverTimestamp(),
    })));
  await check('a linked signer CAN sign their own line, with its log entry', () =>
    assertSucceeds(signOwn('member1', 'ln1', 'checkedBy')));
  await check('the other linked signer CAN sign theirs too', () =>
    assertSucceeds(signOwn('elder1', 'ln1', 'collectedBy')));
  await check('once signed, it CANNOT be signed again', () =>
    assertFails(signOwn('member1', 'ln1', 'checkedBy')));
  await check('the signatures are on the form, and nothing else changed', async () => {
    const d = (await assertSucceeds(getDoc(doc(ctxFor('finance1'), 'income_forms/ln1')))).data();
    if (d.checkedBySignature !== 'SIG' || d.collectedBySignature !== 'SIG') throw new Error('not signed');
    if (d.men !== 40 || d.checkedBy !== 'Ruth Banda' || 'preparedBySignature' in d) throw new Error('something else changed');
  });
  await check('finance CAN save a form with its signers linked', () =>
    assertSucceeds(setDoc(doc(ctxFor('finance1'), 'income_forms/ln4'), { ...linkedForm })));
  await check('a link that is not an account id is refused', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'income_forms/ln5'), { ...linkedForm, checkedByUid: 42 })));
  await check('a linked member CANNOT save a whole form', () =>
    assertFails(setDoc(doc(ctxFor('member1'), 'income_forms/ln1'), { ...linkedForm, checkedBySignature: 'X' })));

  console.log('\n--- Profile photos ---');
  const photo = (extra = {}) => ({ data: 'AAAA', contentType: 'image/jpeg', updatedAt: serverTimestamp(), ...extra });
  const photoRef = (who, id) => doc(ctxFor(who), 'profile_pictures/' + id);
  await seedDoc('profile_pictures/member2', { data: 'BBBB', contentType: 'image/jpeg', updatedAt: Timestamp.now() });
  await check('a member CAN put up their own photo', () =>
    assertSucceeds(setDoc(photoRef('member1', 'member1'), photo())));
  await check('a member CAN change their own photo', () =>
    assertSucceeds(setDoc(photoRef('member1', 'member1'), photo({ data: 'CCCC' }))));
  await check('a member CANNOT put up a photo in someone else\'s name', () =>
    assertFails(setDoc(photoRef('member1', 'member2'), photo())));
  await check('not even an Admin can put up a photo for someone', () =>
    assertFails(setDoc(photoRef('admin1', 'member3'), photo())));
  await check('a photo CANNOT be too large', () =>
    assertFails(setDoc(photoRef('member1', 'member1'), photo({ data: 'A'.repeat(250001) }))));
  await check('a photo CANNOT be empty', () =>
    assertFails(setDoc(photoRef('member1', 'member1'), photo({ data: '' }))));
  await check('a photo CANNOT be anything but a JPEG', () =>
    assertFails(setDoc(photoRef('member1', 'member1'), photo({ contentType: 'text/html' }))));
  await check('a photo CANNOT carry extra fields', () =>
    assertFails(setDoc(photoRef('member1', 'member1'), photo({ note: 'x' }))));
  await check('a photo CANNOT be stamped with a made-up time', () =>
    assertFails(setDoc(photoRef('member1', 'member1'), photo({ updatedAt: Timestamp.fromDate(new Date('2026-01-01')) }))));
  await check('a member CAN see their own photo', () =>
    assertSucceeds(getDoc(photoRef('member1', 'member1'))));
  for (const who of ['admin1', 'secretariat1', 'hospitality1', 'pastor1']) {
    await check(`${who} CAN see a member's photo (they keep the Members Directory)`, () =>
      assertSucceeds(getDoc(photoRef(who, 'member2'))));
  }
  for (const who of ['member1', 'elder1', 'finance1', 'oversight1']) {
    await check(`${who} CANNOT see someone else's photo`, () =>
      assertFails(getDoc(photoRef(who, 'member2'))));
  }
  await check('someone not signed in CANNOT see a photo', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'profile_pictures/member2'))));
  await check('photos CANNOT be listed by an ordinary member', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'profile_pictures'))));
  await check('the Secretariat CANNOT delete a member\'s photo', () =>
    assertFails(deleteDoc(photoRef('secretariat1', 'member2'))));
  await check('a member CANNOT delete someone else\'s photo', () =>
    assertFails(deleteDoc(photoRef('member1', 'member2'))));
  await check('a member CAN remove their own photo', () =>
    assertSucceeds(deleteDoc(photoRef('member1', 'member1'))));
  await check('an Admin CAN take down a photo', () =>
    assertSucceeds(deleteDoc(photoRef('admin1', 'member2'))));

  console.log('\n--- Any leader can add events ---');
  const ldRef = (who, id) => doc(ctxFor(who), `events/${id}`);
  const mine = (who, extra = {}) => ({ title: 'Prayer night', createdByUid: who, ...extra });
  const leaders = ['elder1', 'finance1', 'oversight1', 'hospitality1'];
  for (const who of leaders) {
    await check(`${who} CAN add an event`, () =>
      assertSucceeds(setDoc(ldRef(who, `ld-${who}`), mine(who))));
  }
  await check('a plain member CANNOT add an event', () =>
    assertFails(setDoc(ldRef('member1', 'ld-member1'), mine('member1'))));
  await check('someone signed out CANNOT add an event', () =>
    assertFails(setDoc(doc(testEnv.unauthenticatedContext().firestore(), 'events/ld-anon'), mine('x'))));
  await check('a leader CANNOT add an event in someone else\'s name', () =>
    assertFails(setDoc(ldRef('elder1', 'ld-fake'), mine('finance1'))));
  await check('a leader CAN change their own event', () =>
    assertSucceeds(updateDoc(ldRef('elder1', 'ld-elder1'), { title: 'Prayer night (moved)' })));
  await check('a leader CANNOT change another leader\'s event', () =>
    assertFails(updateDoc(ldRef('elder1', 'ld-finance1'), { title: 'Changed' })));
  await check('a leader CANNOT take over an event by changing who added it', () =>
    assertFails(updateDoc(ldRef('elder1', 'ld-finance1'), { createdByUid: 'elder1' })));
  await check('a leader CANNOT change who added their own event', () =>
    assertFails(updateDoc(ldRef('elder1', 'ld-elder1'), { createdByUid: 'finance1' })));
  await check('a leader CANNOT delete another leader\'s event', () =>
    assertFails(deleteDoc(ldRef('elder1', 'ld-finance1'))));
  await check('a plain member CANNOT change a leader\'s event', () =>
    assertFails(updateDoc(ldRef('member1', 'ld-elder1'), { title: 'Changed' })));
  await check('the Pastor CAN change any leader\'s event', () =>
    assertSucceeds(updateDoc(ldRef('pastor1', 'ld-oversight1'), { title: 'Corrected by the Pastor' })));
  await check('the Secretariat CAN change any leader\'s event', () =>
    assertSucceeds(updateDoc(ldRef('secretariat1', 'ld-hospitality1'), { title: 'Corrected by the Secretariat' })));
  await check('the Admin CAN delete any leader\'s event', () =>
    assertSucceeds(deleteDoc(ldRef('admin1', 'ld-oversight1'))));
  await check('a leader CAN delete their own event', () =>
    assertSucceeds(deleteDoc(ldRef('finance1', 'ld-finance1'))));
  await check('an event added before who-added was recorded stays with the managers', async () => {
    await seedDoc('events/old-one', { title: 'Old event' });
    await assertFails(updateDoc(ldRef('elder1', 'old-one'), { title: 'Changed' }));
    await assertFails(deleteDoc(ldRef('elder1', 'old-one')));
    await assertSucceeds(updateDoc(ldRef('pastor1', 'old-one'), { title: 'Changed by the Pastor' }));
  });
  const withPicture = (who, id, event = { title: 'With picture', hasPicture: true, createdByUid: who }) => {
    const db = ctxFor(who);
    const batch = writeBatch(db);
    batch.set(doc(db, `events/${id}`), event);
    batch.set(doc(db, `event_pictures/${id}`), { data: 'AAAA', contentType: 'image/jpeg', updatedAt: serverTimestamp() });
    return batch.commit();
  };
  await check('a leader CAN add an event with its picture', () =>
    assertSucceeds(withPicture('elder1', 'ld-pic-elder')));
  await check('a leader CANNOT put a picture on an event that is not theirs', () => {
    const db = ctxFor('finance1');
    return assertFails(setDoc(doc(db, 'event_pictures/ld-pic-elder'), { data: 'BBBB', contentType: 'image/jpeg', updatedAt: serverTimestamp() }));
  });
  await check('a leader CAN delete their own event together with its picture', () => {
    const db = ctxFor('elder1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'events/ld-pic-elder'));
    batch.delete(doc(db, 'event_pictures/ld-pic-elder'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- Who gave, and who recorded it ---');
  const named = (extra = {}) => ({
    memberName: 'Member', memberUserId: 'member1', memberAccountLabel: 'Member (member1@test.com)',
    recordedBy: 'finance1', recordedByName: 'Mary Finance', amount: 200, currency: 'ZMW',
    date: Timestamp.now(), category: 'tithe', createdAt: serverTimestamp(), ...extra,
  });
  await check('finance CAN record a tithe linked to an account, with who recorded it', () =>
    assertSucceeds(addDoc(collection(ctxFor('finance1'), 'giving'), named())));
  await check('the Admin CAN record a thanksgiving the same way', () =>
    assertSucceeds(addDoc(collection(ctxFor('admin1'), 'giving'), named({ category: 'thanksgiving' }))));
  await seedDoc('giving/who1', { ...named(), createdAt: Timestamp.now() });
  for (const who of ['finance1', 'oversight1', 'pastor1', 'admin1']) {
    await check(`${who} CAN read the whole record: the giver, the account and who recorded it`, async () => {
      const d = (await assertSucceeds(getDoc(doc(ctxFor(who), 'giving/who1')))).data();
      if (d.memberName !== 'Member' || d.memberAccountLabel !== 'Member (member1@test.com)' || d.recordedByName !== 'Mary Finance') {
        throw new Error('part of the record was missing');
      }
    });
  }
  await check('the member CAN read their own record', () =>
    assertSucceeds(getDoc(doc(ctxFor('member1'), 'giving/who1'))));
  for (const who of ['member2', 'elder1', 'hospitality1', 'secretariat1']) {
    await check(`${who} CANNOT read someone else's record`, () =>
      assertFails(getDoc(doc(ctxFor(who), 'giving/who1'))));
  }
  await check('oversight and the Pastor CAN list every record', async () => {
    await assertSucceeds(getDocs(collection(ctxFor('oversight1'), 'giving')));
    await assertSucceeds(getDocs(collection(ctxFor('pastor1'), 'giving')));
  });
  await check('oversight CANNOT record or change one', async () => {
    await assertFails(addDoc(collection(ctxFor('oversight1'), 'giving'), named()));
    await assertFails(updateDoc(doc(ctxFor('oversight1'), 'giving/who1'), { memberAccountLabel: 'Someone Else' }));
  });
  await check('a member CANNOT record giving in their own name', () =>
    assertFails(addDoc(collection(ctxFor('member1'), 'giving'), named({ recordedBy: 'member1', recordedByName: 'Member' }))));

  console.log('\n--- Special service reports shared with everyone ---');
  const sharedDoc = (extra = {}) => ({
    date: Timestamp.fromDate(new Date('2026-12-09')), serviceType: 'special', occasion: 'Day 2 of 3 Days of Power',
    preacher: 'Pastor Mwale', wordSummary: 'Faith', men: 20, women: 30, children: 10,
    testimonies: [{ name: 'Joseph', summary: 'Healed' }], visitors: [], nextWeekLeaders: ['Elder Phiri'],
    updatedAt: serverTimestamp(), ...extra,
  });
  const sharedRef = (who, id) => doc(ctxFor(who), 'service_reports_shared/' + id);
  await seedDoc('service_reports/sp1', { serviceType: 'special', collections: { tithe: 800 } });
  await seedDoc('service_reports/rt1', { serviceType: 'routine', collections: { tithe: 800 } });
  // The shared copy is written in the same step as the report, as the app does.
  const reportWithCopy = (who, id, report, copy) => {
    const db = ctxFor(who);
    const batch = writeBatch(db);
    batch.set(doc(db, 'service_reports/' + id), report);
    batch.set(doc(db, 'service_reports_shared/' + id), copy);
    return batch.commit();
  };
  await check('the Secretariat CAN share a special service\'s report', () =>
    assertSucceeds(setDoc(sharedRef('secretariat1', 'sp1'), sharedDoc())));
  await check('the Admin CAN share a special service\'s report', () =>
    assertSucceeds(setDoc(sharedRef('admin1', 'sp1'), sharedDoc({ preacher: 'Admin edit' }))));
  for (const who of ['member1', 'elder1', 'finance1', 'pastor1', 'hospitality1']) {
    await check(`${who} CANNOT write the shared copy`, () =>
      assertFails(setDoc(sharedRef(who, 'sp1'), sharedDoc())));
  }
  for (const who of ['member1', 'elder1', 'deacon1', 'hospitality1', 'finance1', 'pastor1', 'secretariat1']) {
    await check(`${who} CAN read the shared copy`, () =>
      assertSucceeds(getDoc(sharedRef(who, 'sp1'))));
  }
  await check('someone not signed in CANNOT read it', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'service_reports_shared/sp1'))));
  await check('everyone signed in CAN list the shared copies', () =>
    assertSucceeds(getDocs(collection(ctxFor('member1'), 'service_reports_shared'))));
  await check('but a member still CANNOT read the full report', () =>
    assertFails(getDoc(doc(ctxFor('member1'), 'service_reports/sp1'))));
  await check('a routine service\'s report CANNOT be shared', () =>
    assertFails(setDoc(sharedRef('secretariat1', 'rt1'), sharedDoc())));
  await check('a shared copy CANNOT say it is routine', () =>
    assertFails(setDoc(sharedRef('secretariat1', 'sp1'), sharedDoc({ serviceType: 'routine' }))));
  await check('a copy with no report behind it CANNOT be made', () =>
    assertFails(setDoc(sharedRef('secretariat1', 'nothing-here'), sharedDoc())));
  for (const [field, value] of [
    ['collections', { tithe: 800 }],
    ['specialOffering', ['Honoured pledge: Mrs. Tembo']],
    ['notices', ['Offering of K500']],
    ['secretarySignature', 'AAAA'],
    ['treasurerName', 'Mike Mabai'],
    ['enteredBy', 'Maureen Mwaba'],
  ]) {
    await check(`the shared copy CANNOT carry ${field}`, () =>
      assertFails(setDoc(sharedRef('secretariat1', 'sp1'), sharedDoc({ [field]: value }))));
  }
  await check('a shared copy CANNOT have a very long occasion', () =>
    assertFails(setDoc(sharedRef('secretariat1', 'sp1'), sharedDoc({ occasion: 'x'.repeat(121) }))));
  await check('a report and its shared copy CAN be saved together', () =>
    assertSucceeds(reportWithCopy('secretariat1', 'sp-new',
      { serviceType: 'special', occasion: 'Youth Day', date: Timestamp.fromDate(new Date('2026-12-10')),
        collections: {}, men: 1, women: 1, children: 1, enteredBy: 'M', enteredByUid: 'secretariat1', createdAt: serverTimestamp() },
      sharedDoc({ occasion: 'Youth Day' }))));
  await check('the occasion CAN be saved on a report, and CANNOT be over 120 characters', async () => {
    await assertSucceeds(updateDoc(doc(ctxFor('secretariat1'), 'service_reports/sp-new'), { occasion: 'Youth Day, Day 2' }));
    await assertFails(updateDoc(doc(ctxFor('secretariat1'), 'service_reports/sp-new'), { occasion: 'x'.repeat(121) }));
  });
  await check('an elder CANNOT remove a shared copy', () =>
    assertFails(deleteDoc(sharedRef('elder1', 'sp1'))));
  await check('the Secretariat CAN remove a shared copy (a report that stops being special)', () =>
    assertSucceeds(deleteDoc(sharedRef('secretariat1', 'sp-new'))));
  await check('the Admin CAN delete a report together with its shared copy', () => {
    const db = ctxFor('admin1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'service_reports/sp1'));
    batch.delete(doc(db, 'service_reports_shared/sp1'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- Events with a registration link and a picture ---');
  const evRef = (who, id) => doc(ctxFor(who), `events/${id}`);
  const withLink = (link) => ({ title: 'Youth Night', registerLink: link });
  for (const who of ['pastor1', 'secretariat1', 'admin1']) {
    await check(`${who} CAN add an event with a secure link`, () =>
      assertSucceeds(setDoc(evRef(who, `lk-${who}`), withLink('https://forms.gle/abc123'))));
  }
  await check('member CANNOT add an event with a link', () =>
    assertFails(setDoc(evRef('member1', 'lk-member1'), { ...withLink('https://forms.gle/abc123'), createdByUid: 'member1' })));
  for (const [why, link] of [
    ['a plain http link', 'http://forms.gle/abc'],
    ['a javascript link', 'javascript:alert(1)'],
    ['a link with spaces', 'https://a.com/x y'],
    ['no address after https', 'https://'],
    ['a very long link', 'https://a.com/' + 'x'.repeat(500)],
    ['a number instead of a link', 42],
  ]) {
    await check(`an event CANNOT be saved with ${why}`, () =>
      assertFails(setDoc(evRef('pastor1', 'bad-link'), withLink(link))));
  }
  await check('an event CANNOT say hasPicture as text', () =>
    assertFails(setDoc(evRef('pastor1', 'bad-flag'), { title: 'x', hasPicture: 'yes' })));
  await check('a link can be added to an event later', () =>
    assertSucceeds(updateDoc(evRef('pastor1', 'lk-pastor1'), { registerLink: 'https://example.org/register' })));
  await check('a link can be taken off again', () =>
    assertSucceeds(updateDoc(evRef('pastor1', 'lk-pastor1'), { registerLink: deleteField() })));
  await check('member CANNOT put a link on an event', () =>
    assertFails(updateDoc(evRef('member1', 'lk-admin1'), { registerLink: 'https://example.org/x' })));

  const pic = (over = {}) => ({ data: 'AAAA', contentType: 'image/jpeg', updatedAt: serverTimestamp(), ...over });
  const savePicture = (who, id, over = {}, event = { title: 'With picture', hasPicture: true }) => {
    const db = ctxFor(who);
    const batch = writeBatch(db);
    if (event) batch.set(doc(db, `events/${id}`), event);
    batch.set(doc(db, `event_pictures/${id}`), pic(over));
    return batch.commit();
  };
  await check('pastor CAN save an event together with its picture', () =>
    assertSucceeds(savePicture('pastor1', 'pic1')));
  await check('admin CAN save an event together with its picture', () =>
    assertSucceeds(savePicture('admin1', 'pic2')));
  await check('a picture CANNOT be saved without its event', () =>
    assertFails(savePicture('pastor1', 'orphan', {}, null)));
  await check('elder CANNOT save a picture', () =>
    assertFails(savePicture('elder1', 'pic3')));
  await check('member CANNOT save a picture', () =>
    assertFails(savePicture('member1', 'pic4')));
  for (const [why, over] of [
    ['one that is too big', { data: 'A'.repeat(700001) }],
    ['an empty one', { data: '' }],
    ['one that is not a JPEG', { contentType: 'image/svg+xml' }],
    ['one with an extra field', { link: 'https://x.com' }],
    ['one with a made-up time', { updatedAt: new Date('2020-01-01') }],
  ]) {
    await check(`CANNOT save ${why}`, () =>
      assertFails(savePicture('pastor1', 'bad-pic', over)));
  }
  await check('CAN save one near the largest size', () =>
    assertSucceeds(savePicture('pastor1', 'big-pic', { data: 'A'.repeat(700000) })));
  await check('any signed-in member CAN read an event picture', () =>
    assertSucceeds(getDoc(doc(ctxFor('member1'), 'event_pictures/pic1'))));
  await check('someone signed out CANNOT read an event picture', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'event_pictures/pic1'))));
  await check('member CANNOT delete a picture', () =>
    assertFails(deleteDoc(doc(ctxFor('member1'), 'event_pictures/pic1'))));
  await check('pastor CAN delete the event and its picture together', () => {
    const db = ctxFor('pastor1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'events/pic1'));
    batch.delete(doc(db, 'event_pictures/pic1'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- The month\'s theme on Home ---');
  const themeDoc = (uid, over = {}) => ({
    theme: 'Walking in faith', scripture: '', message: '', year: 2026, month: 12,
    updatedByUid: uid, updatedByName: 'Someone', updatedAt: serverTimestamp(), ...over,
  });
  const themeRef = (uid) => doc(ctxFor(uid), 'church_settings/monthly_theme');
  for (const who of ['member1', 'elder1', 'finance1', 'hospitality1', 'oversight1']) {
    await check(`${who} CANNOT set the theme`, () =>
      assertFails(setDoc(themeRef(who), themeDoc(who))));
  }
  for (const who of ['pastor1', 'secretariat1', 'admin1']) {
    await check(`${who} CAN set the theme`, () =>
      assertSucceeds(setDoc(themeRef(who), themeDoc(who))));
  }
  await check('member CAN read the theme', () =>
    assertSucceeds(getDoc(themeRef('member1'))));
  await check('someone signed out CANNOT read the theme', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'church_settings/monthly_theme'))));
  for (const [why, over] of [
    ['with no theme', { theme: '' }],
    ['with a very long theme', { theme: 'x'.repeat(151) }],
    ['with a very long message', { message: 'x'.repeat(801) }],
    ['for month 13', { month: 13 }],
    ['with the month as words', { month: 'December' }],
    ['under another person\'s id', { updatedByUid: 'admin1' }],
    ['with an extra field', { picture: 'x' }],
    ['with 32 daily verses', { verses: Array.from({ length: 32 }, () => ({ text: 'a', reference: 'b' })) }],
    ['with the verses as one string', { verses: 'John 3:16' }],
  ]) {
    await check(`pastor CANNOT save the theme ${why}`, () =>
      assertFails(setDoc(themeRef('pastor1'), themeDoc('pastor1', over))));
  }
  await check('pastor CAN save the theme with a month of daily verses', () =>
    assertSucceeds(setDoc(themeRef('pastor1'), themeDoc('pastor1', {
      verses: Array.from({ length: 31 }, (_, i) => ({ text: 'Verse ' + i, reference: 'Psalm ' + (i + 1) })) }))));
  await check('member CANNOT delete the theme', () => assertFails(deleteDoc(themeRef('member1'))));

  console.log('\n--- The church giving account ---');
  const account = (uid, over = {}) => ({
    bankName: 'Example Bank', accountName: 'Example Church', accountNumber: '0000000000000',
    branch: '', note: '', updatedByUid: uid, updatedByName: 'Admin', updatedAt: serverTimestamp(),
    ...over,
  });
  const accountRef = (uid) => doc(ctxFor(uid), 'church_settings/giving_details');
  for (const who of ['finance1', 'pastor1', 'secretariat1', 'oversight1', 'member1']) {
    await check(`${who} CANNOT add the giving account`, () =>
      assertFails(setDoc(accountRef(who), account(who))));
  }
  await check('admin CAN add the giving account', () =>
    assertSucceeds(setDoc(accountRef('admin1'), account('admin1'))));
  for (const who of ['member1', 'finance1', 'pastor1']) {
    await check(`${who} CAN read the giving account`, () =>
      assertSucceeds(getDoc(accountRef(who))));
  }
  await check('someone signed out CANNOT read the giving account', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'church_settings/giving_details'))));
  for (const who of ['finance1', 'pastor1', 'member1']) {
    await check(`${who} CANNOT change the account number`, () =>
      assertFails(updateDoc(accountRef(who), {
        accountNumber: '9999999999', updatedByUid: who, updatedAt: serverTimestamp() })));
  }
  await check('admin CAN correct it', () =>
    assertSucceeds(setDoc(accountRef('admin1'), account('admin1', { accountNumber: '1111111111' }))));
  for (const [why, over] of [
    ['under another person\'s id', { updatedByUid: 'finance1' }],
    ['with a made-up time', { updatedAt: new Date('2020-01-01') }],
    ['with letters in the number', { accountNumber: '12345abc' }],
    ['with too short a number', { accountNumber: '12345' }],
    ['with no account name', { accountName: '' }],
    ['with an extra field', { payTo: 'someone' }],
    ['with a very long note', { note: 'x'.repeat(501) }],
  ]) {
    await check(`admin CANNOT save it ${why}`, () =>
      assertFails(setDoc(accountRef('admin1'), account('admin1', over))));
  }
  await check('admin CANNOT delete it', () => assertFails(deleteDoc(accountRef('admin1'))));
  await check('admin CANNOT add some other setting', () =>
    assertFails(setDoc(doc(ctxFor('admin1'), 'church_settings/other'), account('admin1'))));
  await check('admin CAN save it with its activity log entry in one batch', () => {
    const db = ctxFor('admin1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'church_settings/giving_details'), account('admin1'));
    batch.set(doc(db, 'audit_log/giving-account-1'), {
      action: 'update', entity: 'giving_details', entityId: 'giving_details',
      summary: 'Giving account', detail: 'Now: x', userId: 'admin1', userName: 'Admin',
      createdAt: serverTimestamp() });
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- The alerts server\'s list of alerts already sent ---');
  await seedDoc('push_sent/event_e1', { by: 'admin1' });
  for (const who of ['admin1', 'pastor1', 'member1']) {
    await check(`${who} CANNOT read what has been sent`, () =>
      assertFails(getDoc(doc(ctxFor(who), 'push_sent/event_e1'))));
    await check(`${who} CANNOT mark an alert as already sent`, () =>
      assertFails(setDoc(doc(ctxFor(who), `push_sent/blocked_${who}`), { by: who })));
    await check(`${who} CANNOT remove a mark so an alert goes again`, () =>
      assertFails(deleteDoc(doc(ctxFor(who), 'push_sent/event_e1'))));
  }

  console.log('\n--- Registered people in the Members Directory ---');
  for (const who of ['secretariat1', 'hospitality1', 'pastor1']) {
    await check(`${who} CAN list registered people`, () =>
      assertSucceeds(getDocs(collection(ctxFor(who), 'users'))));
  }
  for (const who of ['member1', 'elder1', 'oversight1']) {
    await check(`${who} CANNOT list registered people`, () =>
      assertFails(getDocs(collection(ctxFor(who), 'users'))));
  }
  await check('secretariat CANNOT change another person\'s profile', () =>
    assertFails(updateDoc(doc(ctxFor('secretariat1'), 'users/member1'), { name: 'Changed' })));
  await check('hospitality CANNOT give another person a role', () =>
    assertFails(updateDoc(doc(ctxFor('hospitality1'), 'users/member1'), { roles: ['elder'] })));
  await check('secretariat CANNOT delete an account profile', () =>
    assertFails(deleteDoc(doc(ctxFor('secretariat1'), 'users/member1'))));

  console.log('\n--- Attendance ---');
  await check('member CANNOT read attendance', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'attendance'))));
  await check('elder CAN read attendance', () =>
    assertSucceeds(getDocs(collection(ctxFor('elder1'), 'attendance'))));

  console.log('\n--- Announcements (leaders-only enforcement) ---');
  await check('member CAN read public announcement', () =>
    assertSucceeds(getDoc(doc(ctxFor('member1'), 'announcements/pub1'))));
  await check('member CANNOT read leaders-only announcement', () =>
    assertFails(getDoc(doc(ctxFor('member1'), 'announcements/priv1'))));
  await check('elder CAN read leaders-only announcement', () =>
    assertSucceeds(getDoc(doc(ctxFor('elder1'), 'announcements/priv1'))));

  await seedDoc('announcements/fix1', { title: 'Sunday at 8', content: 'Service at 8', targetAudience: 'all', createdBy: 'Admin' });
  const fix = { title: 'Sunday at 9', content: 'Service at 9', targetAudience: 'all', editedAt: serverTimestamp() };
  for (const who of ['admin1', 'secretariat1', 'pastor1', 'elder1']) {
    await check(`${who} CAN correct an announcement`, () =>
      assertSucceeds(updateDoc(doc(ctxFor(who), 'announcements/fix1'), fix)));
  }
  for (const who of ['member1', 'finance1', 'hospitality1']) {
    await check(`${who} CANNOT correct an announcement`, () =>
      assertFails(updateDoc(doc(ctxFor(who), 'announcements/fix1'), fix)));
  }

  console.log('\n--- Prayer requests ---');
  await check('member CAN read own prayer request', () =>
    assertSucceeds(getDoc(doc(ctxFor('member1'), 'prayer_requests/p1'))));
  await check('other member CANNOT read someone else\'s prayer request', async () => {
    await seedUser('member2', 'member');
    return assertFails(getDoc(doc(ctxFor('member2'), 'prayer_requests/p1')));
  });
  if (OPEN) {
    await check('elder CAN read any prayer request', () =>
      assertSucceeds(getDoc(doc(ctxFor('elder1'), 'prayer_requests/p1'))));
  } else {
    await check('elder CANNOT read someone else\'s prayer request (only the Pastor can)', () =>
      assertFails(getDoc(doc(ctxFor('elder1'), 'prayer_requests/p1'))));
    await check('pastor CAN read any prayer request', () =>
      assertSucceeds(getDoc(doc(ctxFor('pastor1'), 'prayer_requests/p1'))));
  }

  console.log('\n--- Prayer requests: the author chooses who sees them ---');
  await seedUser('deacon1', 'deacon');
  await seedUser('deaconess1', 'deaconess');
  await seedDoc('users/eldpastor1', { role: 'member', roles: ['elder', 'pastor'] });
  const pr = (audience) => ({ userId: 'member1', userName: 'M', request: 'pray', status: 'pending', ...(audience ? { audience } : {}) });
  await seedDoc('prayer_requests/aud_pastor', pr('pastor'));
  await seedDoc('prayer_requests/aud_elders', pr('pastor_elders'));
  await seedDoc('prayer_requests/aud_leaders', pr('leaders'));
  await seedDoc('prayer_requests/aud_change', pr('pastor'));
  await seedDoc('prayer_requests/legacy_ok', pr(null)); // as the app wrote it before the choice: has a status, no audience
  const readable = (uid, id) => getDoc(doc(ctxFor(uid), 'prayer_requests/' + id));
  const asks = (uid, audiences) => getDocs(query(collection(ctxFor(uid), 'prayer_requests'), where('audience', 'in', audiences)));
  const ALL = ['pastor', 'pastor_elders', 'leaders'];

  if (OPEN) {
  await check('author CAN read their own, whichever audience', async () => {
    for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders']) await assertSucceeds(readable('member1', id));
  });
  await check('pastor CAN read all three audiences', async () => {
    for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders']) await assertSucceeds(readable('pastor1', id));
  });
  await check('pastor CAN list every audience', () => assertSucceeds(asks('pastor1', ALL)));
  await check('elder CANNOT read a Pastor-only request', () => assertFails(readable('elder1', 'aud_pastor')));
  await check('elder CAN read Pastor-and-Elders and All-leaders', async () => {
    await assertSucceeds(readable('elder1', 'aud_elders'));
    await assertSucceeds(readable('elder1', 'aud_leaders'));
  });
  await check('elder CAN list the two audiences they may read', () => assertSucceeds(asks('elder1', ['pastor_elders', 'leaders'])));
  await check('elder CANNOT list the Pastor-only audience', () => assertFails(asks('elder1', ALL)));
  for (const who of ['deacon1', 'deaconess1', 'secretariat1', 'admin1']) {
    await check(who + ' CANNOT read Pastor-only or Pastor-and-Elders', async () => {
      await assertFails(readable(who, 'aud_pastor'));
      await assertFails(readable(who, 'aud_elders'));
    });
    await check(who + ' CAN read an All-leaders request and list that audience', async () => {
      await assertSucceeds(readable(who, 'aud_leaders'));
      await assertSucceeds(asks(who, ['leaders']));
    });
  }
  await check('another member CANNOT read any of them', async () => {
    for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders']) await assertFails(readable('member2', id));
  });
  await check('finance and oversight CANNOT read prayer requests', async () => {
    await assertFails(readable('finance1', 'aud_leaders'));
    await assertFails(readable('oversight1', 'aud_leaders'));
  });
  await check('a leader with two roles gets the wider access', async () => {
    await assertSucceeds(readable('eldpastor1', 'aud_pastor'));
  });
  await check('a request from before the choice reads as All-leaders', async () => {
    await assertSucceeds(readable('elder1', 'p1'));
    await assertSucceeds(readable('deacon1', 'p1'));
    await assertSucceeds(readable('pastor1', 'p1'));
  });

  await check('a new request CAN be created with each valid audience', async () => {
    for (const a of ALL) await assertSucceeds(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr(a)));
  });
  await check('a new request CANNOT be created without an audience', () =>
    assertFails(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr(null))));
  await check('a new request CANNOT use an unknown audience', () =>
    assertFails(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr('everyone'))));
  await check('a new request CANNOT be created in someone else\'s name', () =>
    assertFails(addDoc(collection(ctxFor('member2'), 'prayer_requests'), pr('pastor'))));

  await check('author CAN change who sees their request', () =>
    assertSucceeds(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_change'), { audience: 'leaders' })));
  await check('author CANNOT set an unknown audience', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_elders'), { audience: 'everyone' })));
  await check('author CAN reword a request from before the choice, without touching its audience', () =>
    assertSucceeds(updateDoc(doc(ctxFor('member1'), 'prayer_requests/legacy_ok'), { request: 'pray for me, updated' })));
  await check('pastor CAN mark a request answered', () =>
    assertSucceeds(updateDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_elders'), { status: 'answered' })));
  await check('a leader CANNOT widen who sees someone else\'s request', () =>
    assertFails(updateDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_elders'), { audience: 'leaders' })));
  await check('a leader CANNOT reword someone else\'s request', () =>
    assertFails(updateDoc(doc(ctxFor('elder1'), 'prayer_requests/aud_elders'), { request: 'defaced' })));
  await check('elder CANNOT mark or delete a Pastor-only request', async () => {
    await assertFails(updateDoc(doc(ctxFor('elder1'), 'prayer_requests/aud_pastor'), { status: 'answered' }));
    await assertFails(deleteDoc(doc(ctxFor('elder1'), 'prayer_requests/aud_pastor')));
  });
  await check('a leader CANNOT delete a request shared only with a smaller group', () =>
    assertFails(deleteDoc(doc(ctxFor('deacon1'), 'prayer_requests/aud_elders'))));
  await check('pastor CAN delete a request shared with them', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_elders'))));
  } else {
    // Sharing is switched off: only the Pastor (and the author) read a request,
    // whatever audience it carries.
    for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders', 'p1']) {
      await check('pastor CAN read ' + id, () => assertSucceeds(readable('pastor1', id)));
    }
    await check('pastor CAN list every audience', () => assertSucceeds(asks('pastor1', ALL)));
    await check('author CAN still read their own, whatever it carries', async () => {
      for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders']) await assertSucceeds(readable('member1', id));
    });
    for (const who of ['elder1', 'deacon1', 'deaconess1', 'secretariat1', 'admin1', 'finance1', 'oversight1', 'member2']) {
      await check(who + ' CANNOT read any request, even one marked All leaders', async () => {
        for (const id of ['aud_pastor', 'aud_elders', 'aud_leaders', 'p1']) await assertFails(readable(who, id));
      });
    }
    await check('elder CANNOT list any audience', () => assertFails(asks('elder1', ['leaders'])));
    await check('admin CANNOT list any audience', () => assertFails(asks('admin1', ['leaders'])));
    await check('a leader CAN read their own request', async () => {
      await seedDoc('prayer_requests/deacon_own', { userId: 'deacon1', userName: 'D', request: 'pray', status: 'pending', audience: 'pastor' });
      await assertSucceeds(readable('deacon1', 'deacon_own'));
    });

    await check('a new request CAN be created for the Pastor only', () =>
      assertSucceeds(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr('pastor'))));
    for (const a of ['pastor_elders', 'leaders', 'everyone']) {
      await check('a new request CANNOT be created as ' + a, () =>
        assertFails(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr(a))));
    }
    await check('a new request CANNOT be created without an audience', () =>
      assertFails(addDoc(collection(ctxFor('member1'), 'prayer_requests'), pr(null))));

    await check('author CAN reword a request that still carries an old audience', () =>
      assertSucceeds(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_leaders'), { request: 'reworded' })));
    await check('author CAN reword a request from before the choice', () =>
      assertSucceeds(updateDoc(doc(ctxFor('member1'), 'prayer_requests/legacy_ok'), { request: 'reworded' })));
    await check('author CAN make an old request Pastor-only', () =>
      assertSucceeds(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_elders'), { audience: 'pastor' })));
    await check('author CANNOT widen a request to leaders', () =>
      assertFails(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_change'), { audience: 'leaders' })));
    await check('author CANNOT widen a request to Pastor and Elders', () =>
      assertFails(updateDoc(doc(ctxFor('member1'), 'prayer_requests/aud_change'), { audience: 'pastor_elders' })));

    await check('pastor CAN mark a request answered', () =>
      assertSucceeds(updateDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_pastor'), { status: 'answered' })));
    await check('pastor CANNOT reword or widen someone else\'s request', async () => {
      await assertFails(updateDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_change'), { request: 'defaced' }));
      await assertFails(updateDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_change'), { audience: 'leaders' }));
    });
    await check('elder CANNOT mark or delete a request', async () => {
      await assertFails(updateDoc(doc(ctxFor('elder1'), 'prayer_requests/aud_pastor'), { status: 'answered' }));
      await assertFails(deleteDoc(doc(ctxFor('elder1'), 'prayer_requests/aud_pastor')));
    });
    await check('admin CANNOT mark or delete a request', async () => {
      await assertFails(updateDoc(doc(ctxFor('admin1'), 'prayer_requests/aud_leaders'), { status: 'answered' }));
      await assertFails(deleteDoc(doc(ctxFor('admin1'), 'prayer_requests/aud_leaders')));
    });
    await check('pastor CAN delete a request', () =>
      assertSucceeds(deleteDoc(doc(ctxFor('pastor1'), 'prayer_requests/aud_elders'))));
  }

  console.log('\n--- Pledges ---');
  const ts = (d) => Timestamp.fromDate(new Date(d));
  const pledgeDoc = (uid, extra = {}) => ({
    userId: uid, memberName: 'Member', amount: 500, madeOn: ts('2026-11-01'),
    dueDate: ts('2026-12-25'), note: 'Building fund', status: 'open',
    createdBy: 'Member', createdAt: serverTimestamp(), ...extra,
  });
  const seeded = (uid) => ({ ...pledgeDoc(uid), createdAt: ts('2026-11-01') });
  const pledges = (uid) => collection(ctxFor(uid), 'pledges');
  const pledgeRef = (uid, id) => doc(ctxFor(uid), 'pledges/' + id);
  for (const id of ['pl_read', 'pl_a', 'pl_b', 'pl_c', 'pl_d', 'pl_e', 'pl_f', 'pl_g', 'pl_h']) {
    await seedDoc('pledges/' + id, seeded('member1'));
  }

  await check('member CAN make their own pledge', () =>
    assertSucceeds(addDoc(pledges('member1'), pledgeDoc('member1'))));
  await check('member CANNOT make a pledge in someone else\'s name', () =>
    assertFails(addDoc(pledges('member2'), pledgeDoc('member1'))));
  await check('finance CAN record a pledge for a member', () =>
    assertSucceeds(addDoc(pledges('finance1'), pledgeDoc('member1', { createdBy: 'Finance' }))));
  await check('admin CAN record a pledge for a member', () =>
    assertSucceeds(addDoc(pledges('admin1'), pledgeDoc('member1'))));
  await check('elder CANNOT record a pledge for a member', () =>
    assertFails(addDoc(pledges('elder1'), pledgeDoc('member1'))));
  await check('pastor CANNOT record a pledge for a member', () =>
    assertFails(addDoc(pledges('pastor1'), pledgeDoc('member1'))));
  await check('anonymous CANNOT make a pledge', () =>
    assertFails(addDoc(collection(testEnv.unauthenticatedContext().firestore(), 'pledges'), pledgeDoc('member1'))));

  await check('a pledge CANNOT be created with a zero amount', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { amount: 0 }))));
  await check('a pledge CANNOT be created with a negative amount', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { amount: -50 }))));
  await check('a pledge CANNOT be created with an amount written as text', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { amount: '500' }))));
  await check('a pledge CANNOT be created already fulfilled', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { status: 'fulfilled' }))));
  await check('a pledge CANNOT carry extra fields', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { paid: 500 }))));
  await check('a pledge CANNOT have a note over 200 characters', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { note: 'x'.repeat(201) }))));
  await check('a pledge CANNOT have an empty name', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { memberName: '' }))));
  await check('a pledge CANNOT have a due date that is not a date', () =>
    assertFails(addDoc(pledges('member1'), pledgeDoc('member1', { dueDate: 'Christmas' }))));

  await check('member CAN read their own pledge', () =>
    assertSucceeds(getDoc(pledgeRef('member1', 'pl_read'))));
  await check('member CAN list their own pledges', () =>
    assertSucceeds(getDocs(query(pledges('member1'), where('userId', '==', 'member1')))));
  await check('another member CANNOT read it', () =>
    assertFails(getDoc(pledgeRef('member2', 'pl_read'))));
  await check('a member CANNOT list everyone\'s pledges', () =>
    assertFails(getDocs(pledges('member2'))));
  for (const who of ['finance1', 'admin1', 'pastor1', 'oversight1']) {
    await check(who + ' CAN read a member\'s pledge', () =>
      assertSucceeds(getDoc(pledgeRef(who, 'pl_read'))));
  }
  await check('finance CAN list everyone\'s pledges', () =>
    assertSucceeds(getDocs(pledges('finance1'))));
  await check('elder CANNOT read a member\'s pledge', () =>
    assertFails(getDoc(pledgeRef('elder1', 'pl_read'))));

  await check('owner CAN change the amount, due date and note', () =>
    assertSucceeds(updateDoc(pledgeRef('member1', 'pl_a'),
      { amount: 800, dueDate: ts('2027-01-31'), note: 'Moved to January' })));
  await check('owner CAN cancel their pledge', () =>
    assertSucceeds(updateDoc(pledgeRef('member1', 'pl_b'), { status: 'cancelled' })));
  await check('owner CANNOT mark it fulfilled themselves', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pl_c'), { status: 'fulfilled' })));
  await check('owner CANNOT hand it to another account', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pl_d'), { userId: 'member2' })));
  await check('owner CANNOT backdate when it was made', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pl_e'), { madeOn: ts('2020-01-01') })));
  await check('owner CANNOT set a negative amount', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pl_f'), { amount: -1 })));
  await check('another member CANNOT change it', () =>
    assertFails(updateDoc(pledgeRef('member2', 'pl_g'), { amount: 1 })));
  await check('finance CAN change a member\'s pledge', () =>
    assertSucceeds(updateDoc(pledgeRef('finance1', 'pl_g'), { amount: 600 })));
  await check('pastor CANNOT change a member\'s pledge', () =>
    assertFails(updateDoc(pledgeRef('pastor1', 'pl_h'), { amount: 1 })));

  await check('another member CANNOT delete a pledge', () =>
    assertFails(deleteDoc(pledgeRef('member2', 'pl_h'))));
  await check('owner CAN delete their own pledge', () =>
    assertSucceeds(deleteDoc(pledgeRef('member1', 'pl_h'))));
  await check('finance CAN delete a member\'s pledge', () =>
    assertSucceeds(deleteDoc(pledgeRef('finance1', 'pl_f'))));

  console.log('\n--- Pledges for people who are not registered ---');
  // No account: an empty userId. Finance records the payments on the pledge.
  const guestDoc = (extra = {}) => pledgeDoc('', { memberName: 'John Phiri', createdBy: 'Finance', payments: [], ...extra });
  const guestSeed = () => ({ ...guestDoc(), createdAt: ts('2026-11-01') });
  const pay = (amount) => ({ amount, date: ts('2026-11-20'), note: '' });
  for (const id of ['pg_read', 'pg_a', 'pg_b', 'pg_c', 'pg_d', 'pg_e', 'pg_f', 'pg_g']) {
    await seedDoc('pledges/' + id, guestSeed());
  }

  await check('finance CAN record a pledge for someone not registered', () =>
    assertSucceeds(addDoc(pledges('finance1'), guestDoc())));
  await check('admin CAN record a pledge for someone not registered', () =>
    assertSucceeds(addDoc(pledges('admin1'), guestDoc())));
  await check('a member CANNOT record a pledge with no account', () =>
    assertFails(addDoc(pledges('member1'), guestDoc())));
  await check('pastor CANNOT record a pledge with no account', () =>
    assertFails(addDoc(pledges('pastor1'), guestDoc())));
  await check('elder CANNOT record a pledge with no account', () =>
    assertFails(addDoc(pledges('elder1'), guestDoc())));
  await check('a pledge with no account still needs a name', () =>
    assertFails(addDoc(pledges('finance1'), guestDoc({ memberName: '' }))));
  await check('a pledge with no account still needs a sensible amount', () =>
    assertFails(addDoc(pledges('finance1'), guestDoc({ amount: 0 }))));
  await check('a pledge with a missing account field is refused', async () => {
    const d = guestDoc();
    delete d.userId;
    await assertFails(addDoc(pledges('finance1'), d));
  });

  await check('finance CAN record a payment on it', () =>
    assertSucceeds(updateDoc(pledgeRef('finance1', 'pg_a'), { payments: [pay(100)] })));
  await check('admin CAN record a payment on it', () =>
    assertSucceeds(updateDoc(pledgeRef('admin1', 'pg_b'), { payments: [pay(50), pay(25)] })));
  await check('finance CAN take a payment off again', async () => {
    await assertSucceeds(updateDoc(pledgeRef('finance1', 'pg_c'), { payments: [pay(10)] }));
    await assertSucceeds(updateDoc(pledgeRef('finance1', 'pg_c'), { payments: [] }));
  });
  await check('a member CANNOT record a payment on it', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pg_d'), { payments: [pay(100)] })));
  await check('pastor CANNOT record a payment on it', () =>
    assertFails(updateDoc(pledgeRef('pastor1', 'pg_d'), { payments: [pay(100)] })));
  await check('elder CANNOT record a payment on it', () =>
    assertFails(updateDoc(pledgeRef('elder1', 'pg_d'), { payments: [pay(100)] })));
  await check('payments CANNOT be written as something other than a list', () =>
    assertFails(updateDoc(pledgeRef('finance1', 'pg_e'), { payments: 'ZMW 100' })));
  await check('payments CANNOT run past 200 entries', () =>
    assertFails(updateDoc(pledgeRef('finance1', 'pg_e'), { payments: Array.from({ length: 201 }, () => pay(1)) })));
  await check('finance CAN change the amount and note on it', () =>
    assertSucceeds(updateDoc(pledgeRef('finance1', 'pg_f'), { amount: 800, note: 'Roof' })));
  await check('finance CANNOT hand it to an account afterwards', () =>
    assertFails(updateDoc(pledgeRef('finance1', 'pg_f'), { userId: 'member1' })));
  await check('finance CANNOT rename whose it is', () =>
    assertFails(updateDoc(pledgeRef('finance1', 'pg_f'), { memberName: 'Someone Else' })));

  await check('a member CANNOT read it', () =>
    assertFails(getDoc(pledgeRef('member1', 'pg_read'))));
  await check('a member listing their own pledges does not get it', async () => {
    const snap = await assertSucceeds(getDocs(query(pledges('member1'), where('userId', '==', 'member1'))));
    if (snap.docs.some((d) => d.id === 'pg_read')) throw new Error('member saw a pledge that is not theirs');
  });
  for (const who of ['finance1', 'admin1', 'pastor1']) {
    await check(who + ' CAN read it', () =>
      assertSucceeds(getDoc(pledgeRef(who, 'pg_read'))));
  }
  await check('elder CANNOT read it', () =>
    assertFails(getDoc(pledgeRef('elder1', 'pg_read'))));

  await check('finance CAN delete it', () =>
    assertSucceeds(deleteDoc(pledgeRef('finance1', 'pg_g'))));
  await check('a member CANNOT delete it', () =>
    assertFails(deleteDoc(pledgeRef('member1', 'pg_read'))));

  // A registered member's pledge never carries hand-typed payments: theirs are
  // counted from the giving recorded in their name.
  await check('a registered pledge CANNOT be created with payments on it', () =>
    assertFails(addDoc(pledges('finance1'), pledgeDoc('member1', { payments: [pay(100)] }))));
  await check('a member CANNOT add payments to their own pledge', async () => {
    await seedDoc('pledges/pl_own', seeded('member1'));
    await assertFails(updateDoc(pledgeRef('member1', 'pl_own'), { payments: [pay(500)] }));
  });
  await check('finance CANNOT add payments to a registered member\'s pledge', () =>
    assertFails(updateDoc(pledgeRef('finance1', 'pl_own'), { payments: [pay(500)] })));

  console.log('\n--- A pledge change carries its time, for the alert ---');
  for (const id of ['pl_t1', 'pl_t2', 'pl_t3', 'pl_t4']) await seedDoc('pledges/' + id, seeded('member1'));
  await check('member CAN change their pledge, stamped with the time', () =>
    assertSucceeds(updateDoc(pledgeRef('member1', 'pl_t1'), { amount: 600, updatedAt: serverTimestamp() })));
  await check('member CAN cancel their pledge, stamped with the time', () =>
    assertSucceeds(updateDoc(pledgeRef('member1', 'pl_t2'), { status: 'cancelled', updatedAt: serverTimestamp() })));
  await check('a change CANNOT be stamped with a made-up time', () =>
    assertFails(updateDoc(pledgeRef('member1', 'pl_t3'), { amount: 600, updatedAt: ts('2026-12-01') })));
  await check('a change without a time still works (older app copies)', () =>
    assertSucceeds(updateDoc(pledgeRef('member1', 'pl_t4'), { amount: 700 })));
  await check('finance CAN change a member\'s pledge, stamped with the time', () =>
    assertSucceeds(updateDoc(pledgeRef('finance1', 'pl_t4'), { dueDate: ts('2027-01-31'), updatedAt: serverTimestamp() })));
  await check('another member CANNOT stamp someone else\'s pledge', () =>
    assertFails(updateDoc(pledgeRef('member2', 'pl_t4'), { updatedAt: serverTimestamp() })));

  console.log('\n--- Signup role-escalation lockdown ---');
  await check('new user CAN self-signup as member', () =>
    assertSucceeds(setDoc(doc(ctxFor('newbie1'), 'users/newbie1'), { role: 'member', email: 'newbie1@test.com' })));
  await check('new user CANNOT self-signup as admin', () =>
    assertFails(setDoc(doc(ctxFor('newbie2'), 'users/newbie2'), { role: 'admin', email: 'newbie2@test.com' })));
  await check('new user CANNOT self-signup as finance', () =>
    assertFails(setDoc(doc(ctxFor('newbie3'), 'users/newbie3'), { role: 'finance', email: 'newbie3@test.com' })));
  console.log('\n--- Role requests at sign-up (Admin approves) ---');
  await check('sign-up CAN ask for finance but is still only a member', async () => {
    await assertSucceeds(setDoc(doc(ctxFor('asker1'), 'users/asker1'),
      { role: 'member', email: 'asker1@test.com', requestedRole: 'finance' }));
    // asking grants nothing: the finance records stay closed
    await assertFails(getDocs(collection(ctxFor('asker1'), 'giving')));
  });
  await check('sign-up CANNOT ask for admin', () =>
    assertFails(setDoc(doc(ctxFor('asker2'), 'users/asker2'),
      { role: 'member', email: 'asker2@test.com', requestedRole: 'admin' })));
  await check('sign-up CANNOT ask for a made-up role', () =>
    assertFails(setDoc(doc(ctxFor('asker3'), 'users/asker3'),
      { role: 'member', email: 'asker3@test.com', requestedRole: 'superuser' })));
  await check('sign-up CANNOT ask and grant themselves in one go', () =>
    assertFails(setDoc(doc(ctxFor('asker4'), 'users/asker4'),
      { role: 'member', email: 'asker4@test.com', requestedRole: 'finance', roles: ['finance'] })));
  await check('a requester CANNOT approve themselves', () =>
    assertFails(updateDoc(doc(ctxFor('asker1'), 'users/asker1'), { roles: ['finance'] })));
  await check('a requester CANNOT change their request later', () =>
    assertFails(updateDoc(doc(ctxFor('asker1'), 'users/asker1'), { requestedRole: 'pastor' })));
  await check('admin CAN approve a request and clear it', async () => {
    await assertSucceeds(updateDoc(doc(ctxFor('admin1'), 'users/asker1'),
      { roles: ['finance'], requestedRole: deleteField() }));
    await assertSucceeds(getDocs(collection(ctxFor('asker1'), 'giving')));
  });
  await check('finance CANNOT approve requests', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'users/member1'), { roles: ['finance'] })));

  console.log('\n--- Notifications "last seen" marker ---');
  await check('a user CAN stamp their own notificationsSeenAt with server time', () =>
    assertSucceeds(updateDoc(doc(ctxFor('member1'), 'users/member1'),
      { notificationsSeenAt: serverTimestamp() })));
  await check('a user CANNOT set notificationsSeenAt to a made-up time', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'),
      { notificationsSeenAt: new Date('2020-01-01') })));
  await check('a user CANNOT set notificationsSeenAt to text', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'),
      { notificationsSeenAt: 'now' })));
  await check('a user CANNOT sneak a role change in with the marker', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'),
      { notificationsSeenAt: serverTimestamp(), roles: ['admin'] })));
  await check('a user CANNOT stamp someone else\'s marker', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/elder1'),
      { notificationsSeenAt: serverTimestamp() })));

  await check('existing member CANNOT self-promote to admin', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/member1'), { role: 'admin' })));
  await check('admin CAN promote a member to elder', () =>
    assertSucceeds(updateDoc(doc(ctxFor('admin1'), 'users/member1'), { role: 'elder' })));

  console.log('\n--- Editing and deleting Sunday Income Forms ---');
  await seedDoc('attendance/linked1', { incomeFormId: 'f1', count: 5 });
  await seedDoc('attendance/linked2', { incomeFormId: 'f1', count: 6 });
  await seedDoc('attendance/unlinked1', { count: 3 });
  await check('finance CAN update attendance created by a form', () =>
    assertSucceeds(updateDoc(doc(ctxFor('finance1'), 'attendance/linked1'), { count: 9 })));
  await check('finance CANNOT update attendance not created by a form', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'attendance/unlinked1'), { count: 9 })));
  await check('finance CANNOT relink a form attendance record', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'attendance/linked2'), { incomeFormId: 'other' })));
  await check('finance CANNOT strip the form link from attendance', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'attendance/linked2'), { incomeFormId: '' })));
  await check('finance CAN delete attendance created by a form', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('finance1'), 'attendance/linked2'))));
  await check('finance CANNOT delete attendance not created by a form', () =>
    assertFails(deleteDoc(doc(ctxFor('finance1'), 'attendance/unlinked1'))));
  await check('member CANNOT update form attendance', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'attendance/linked1'), { count: 1 })));
  await check('oversight CANNOT delete form attendance', () =>
    assertFails(deleteDoc(doc(ctxFor('oversight1'), 'attendance/linked1'))));
  await check('finance CAN read attendance, to fill in an income form', () =>
    assertSucceeds(getDoc(doc(ctxFor('finance1'), 'attendance/linked1'))));
  await check('finance CAN list the attendance tracker', () =>
    assertSucceeds(getDocs(collection(ctxFor('finance1'), 'attendance'))));
  await seedDoc('income_forms/edit1', { service: 'sunday' });
  await seedDoc('giving/edit1_tithe', { memberName: 'Tithe', amount: 100, incomeFormId: 'edit1' });
  await seedDoc('attendance/edit1_attendance', { incomeFormId: 'edit1', count: 10 });
  await check('finance CAN edit a form and its derived records in one batch', () => {
    const db = ctxFor('finance1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/edit1'), { service: 'sunday', updated: true }, { merge: true });
    batch.set(doc(db, 'giving/edit1_tithe'), { memberName: 'Tithe', amount: 250, incomeFormId: 'edit1' });
    batch.delete(doc(db, 'giving/edit1_offering'));
    batch.set(doc(db, 'attendance/edit1_attendance'), { incomeFormId: 'edit1', count: 12 });
    return assertSucceeds(batch.commit());
  });
  await check('finance CAN delete a form and its derived records in one batch', () => {
    const db = ctxFor('finance1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'giving/edit1_tithe'));
    batch.delete(doc(db, 'attendance/edit1_attendance'));
    batch.delete(doc(db, 'income_forms/edit1'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- Activity log (audit_log) ---');
  const entry = (uid, action = 'update') => ({
    action, entity: 'income_form', entityId: 'f1', summary: 'Oct 4, 2026',
    detail: 'Total 1 -> 2', userId: uid, userName: uid,
  });
  await seedDoc('audit_log/existing1', entry('finance1'));
  await check('finance CAN add an entry naming themselves', () =>
    assertSucceeds(setDoc(doc(ctxFor('finance1'), 'audit_log/new1'), entry('finance1'))));
  await check('finance CANNOT add an entry in someone else\'s name', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'audit_log/new2'), entry('admin1'))));
  await check('finance CANNOT add an entry with an unknown action', () =>
    assertFails(setDoc(doc(ctxFor('finance1'), 'audit_log/new3'), entry('finance1', 'tamper'))));
  await check('member CANNOT add an entry', () =>
    assertFails(setDoc(doc(ctxFor('member2'), 'audit_log/new4'), entry('member2'))));
  await check('finance CAN read the log', () =>
    assertSucceeds(getDocs(collection(ctxFor('finance1'), 'audit_log'))));
  await check('oversight CAN read the log', () =>
    assertSucceeds(getDocs(collection(ctxFor('oversight1'), 'audit_log'))));
  await check('member CANNOT read the log', () =>
    assertFails(getDocs(collection(ctxFor('member2'), 'audit_log'))));
  await check('finance CANNOT edit an entry', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'audit_log/existing1'), { detail: 'rewritten' })));
  await check('admin CANNOT edit an entry', () =>
    assertFails(updateDoc(doc(ctxFor('admin1'), 'audit_log/existing1'), { detail: 'rewritten' })));
  await check('finance CANNOT delete an entry', () =>
    assertFails(deleteDoc(doc(ctxFor('finance1'), 'audit_log/existing1'))));
  await check('admin CANNOT delete an entry', () =>
    assertFails(deleteDoc(doc(ctxFor('admin1'), 'audit_log/existing1'))));
  await seedDoc('income_forms/aud1', { service: 'sunday' });
  await seedDoc('giving/aud1_tithe', { memberName: 'Tithe', amount: 100, incomeFormId: 'aud1' });
  await seedDoc('attendance/aud1_attendance', { incomeFormId: 'aud1', count: 10 });
  await check('finance CAN delete a form with its log entry in one batch', () => {
    const db = ctxFor('finance1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'giving/aud1_tithe'));
    batch.delete(doc(db, 'attendance/aud1_attendance'));
    batch.delete(doc(db, 'income_forms/aud1'));
    batch.set(doc(db, 'audit_log/del1'), entry('finance1', 'delete'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- Pastor entering a Sunday Income Form ---');
  const aEntry = (uid, action, extra = {}) => ({
    action, entity: 'income_form', entityId: 'pf', summary: 'Nov 29, 2026',
    detail: 'Total 100', userId: uid, userName: uid, ...extra,
  });
  await check('pastor CAN save a form with its giving, attendance and log entry in one batch', () => {
    const db = ctxFor('pastor1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/pf1'), { service: 'sunday' });
    batch.set(doc(db, 'giving/pf1_tithe'), { memberName: 'Tithe', amount: 100, incomeFormId: 'pf1' });
    batch.set(doc(db, 'attendance/pf1_attendance'), { incomeFormId: 'pf1', count: 10 });
    batch.set(doc(db, 'audit_log/pf1_log'), aEntry('pastor1', 'create'));
    return assertSucceeds(batch.commit());
  });
  await check('the Pastor\'s batch can also clear a category with nothing in it', () => {
    const db = ctxFor('pastor1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/pf2'), { service: 'sunday' });
    batch.delete(doc(db, 'giving/pf2_seed')); // never existed
    batch.set(doc(db, 'giving/pf2_tithe'), { memberName: 'Tithe', amount: 100, incomeFormId: 'pf2' });
    batch.set(doc(db, 'attendance/pf2_attendance'), { incomeFormId: 'pf2', count: 10 });
    batch.set(doc(db, 'audit_log/pf2_log'), aEntry('pastor1', 'create'));
    return assertSucceeds(batch.commit());
  });
  await seedDoc('income_forms/pedit', { service: 'sunday' });
  await seedDoc('giving/pedit_tithe', { memberName: 'Tithe', amount: 100, incomeFormId: 'pedit' });
  await seedDoc('giving/pedit_seed', { memberName: 'Seed', amount: 50, incomeFormId: 'pedit' });
  await seedDoc('attendance/pedit_attendance', { incomeFormId: 'pedit', count: 10 });
  await check('pastor CAN correct a form: change it, rewrite a record, drop an emptied one', () => {
    const db = ctxFor('pastor1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/pedit'), { service: 'sunday', updated: true }, { merge: true });
    batch.set(doc(db, 'giving/pedit_tithe'), { memberName: 'Tithe', amount: 120, incomeFormId: 'pedit' });
    batch.delete(doc(db, 'giving/pedit_seed'));
    batch.set(doc(db, 'attendance/pedit_attendance'), { incomeFormId: 'pedit', count: 12 });
    batch.set(doc(db, 'audit_log/pedit_log'), aEntry('pastor1', 'update'));
    return assertSucceeds(batch.commit());
  });

  await check('pastor CANNOT write a giving record on its own, with no form behind it', () =>
    assertFails(setDoc(doc(ctxFor('pastor1'), 'giving/alone'), { memberName: 'Tithe', amount: 100, incomeFormId: 'nothere' })));
  await check('pastor CANNOT record an ordinary contribution', () =>
    assertFails(setDoc(doc(ctxFor('pastor1'), 'giving/plain'), { memberName: 'Ruth', amount: 100 })));
  await check('pastor CANNOT record a gift linked to a member', () =>
    assertFails(setDoc(doc(ctxFor('pastor1'), 'giving/linked'), { memberName: 'Ruth', memberUserId: 'member1', amount: 100 })));
  await check('pastor CANNOT rewrite a recorded contribution by tagging it to a form', () => {
    const db = ctxFor('pastor1');
    const batch = writeBatch(db);
    batch.set(doc(db, 'income_forms/pf3'), { service: 'sunday' });
    batch.set(doc(db, 'giving/own1'), { memberName: 'Own', amount: 1, incomeFormId: 'pf3' });
    return assertFails(batch.commit());
  });
  await check('pastor CANNOT delete a form', () =>
    assertFails(deleteDoc(doc(ctxFor('pastor1'), 'income_forms/pedit'))));
  await check('pastor CANNOT delete a contribution no form made', () =>
    assertFails(deleteDoc(doc(ctxFor('pastor1'), 'giving/own1'))));

  await check('pastor CAN add a log entry for an income form, naming the Pastor', () =>
    assertSucceeds(setDoc(doc(ctxFor('pastor1'), 'audit_log/p_ok'), aEntry('pastor1', 'create'))));
  await check('pastor CANNOT add a log entry naming someone else', () =>
    assertFails(setDoc(doc(ctxFor('pastor1'), 'audit_log/p_forge'), aEntry('finance1', 'create'))));
  await check('pastor CANNOT add a log entry about anything but an income form', () =>
    assertFails(setDoc(doc(ctxFor('pastor1'), 'audit_log/p_other'), aEntry('pastor1', 'delete', { entity: 'giving' }))));
  await check('pastor CANNOT change or remove a log entry', async () => {
    await assertFails(updateDoc(doc(ctxFor('pastor1'), 'audit_log/p_ok'), { detail: 'x' }));
    await assertFails(deleteDoc(doc(ctxFor('pastor1'), 'audit_log/p_ok')));
  });

  for (const who of ['elder1', 'deacon1', 'secretariat1', 'hospitality1', 'oversight1', 'member1']) {
    await check(who + ' CANNOT enter an income form', () =>
      assertFails(setDoc(doc(ctxFor(who), 'income_forms/nope_' + who), { service: 'sunday' })));
  }
  await check('finance still CAN delete a form the Pastor entered', () => {
    const db = ctxFor('finance1');
    const batch = writeBatch(db);
    batch.delete(doc(db, 'giving/pedit_tithe'));
    batch.delete(doc(db, 'attendance/pedit_attendance'));
    batch.delete(doc(db, 'income_forms/pedit'));
    batch.set(doc(db, 'audit_log/pedit_del'), aEntry('finance1', 'delete'));
    return assertSucceeds(batch.commit());
  });

  console.log('\n--- Ministry positions, the leaders directory and phone sign-up ---');
  const choir = { choir: { ministry: 'Choir', title: 'Leader' } };
  const woi = { 'women-of-integrity': { ministry: 'Women of Integrity', title: 'Secretary' } };
  await seedDoc('users/leader1', { role: 'member', email: 'leader1@test.com', positions: choir });
  await seedDoc('users/leader2', { role: 'member', email: 'leader2@test.com', positions: woi });
  await seedDoc('users/asker1', { role: 'member', email: 'asker1@test.com' });
  await seedDoc('users/plain1', { role: 'member', email: 'plain1@test.com' });
  const request = (extra = {}) => ({ role: 'member', email: 'x@test.com', requestedPosition: { ministry: 'Choir', title: 'Leader' }, ...extra });

  await check('sign-up CAN ask for a ministry position', () =>
    assertSucceeds(setDoc(doc(ctxFor('posnew1'), 'users/posnew1'), request({ email: 'posnew1@test.com' }))));
  await check('sign-up CANNOT already hold a position', () =>
    assertFails(setDoc(doc(ctxFor('posnew2'), 'users/posnew2'),
      { role: 'member', email: 'posnew2@test.com', positions: choir })));
  await check('a position request with an extra field is refused', () =>
    assertFails(setDoc(doc(ctxFor('posnew3'), 'users/posnew3'),
      request({ email: 'posnew3@test.com', requestedPosition: { ministry: 'Choir', title: 'Leader', admin: true } }))));
  await check('a position request with an empty title is refused', () =>
    assertFails(setDoc(doc(ctxFor('posnew4'), 'users/posnew4'),
      request({ email: 'posnew4@test.com', requestedPosition: { ministry: 'Choir', title: '' } }))));
  await check('a position request with a very long ministry name is refused', () =>
    assertFails(setDoc(doc(ctxFor('posnew5'), 'users/posnew5'),
      request({ email: 'posnew5@test.com', requestedPosition: { ministry: 'x'.repeat(61), title: 'Leader' } }))));
  await check('sign-up CAN keep a phone number on the profile', () =>
    assertSucceeds(setDoc(doc(ctxFor('phone1'), 'users/phone1'),
      { role: 'member', email: 'phone1@test.com', phone: '260971234567', loginKind: 'phone' })));
  await check('a phone number with letters is refused', () =>
    assertFails(setDoc(doc(ctxFor('phone2'), 'users/phone2'),
      { role: 'member', email: 'phone2@test.com', phone: '26097abc', loginKind: 'phone' })));
  await check('a made-up login kind is refused', () =>
    assertFails(setDoc(doc(ctxFor('phone3'), 'users/phone3'),
      { role: 'member', email: 'phone3@test.com', loginKind: 'admin' })));

  await check('a person CAN ask for a position on their own profile', () =>
    assertSucceeds(updateDoc(doc(ctxFor('asker1'), 'users/asker1'), { requestedPosition: { ministry: 'Youth', title: 'Leader' } })));
  await check('a person CANNOT give themselves a position', () =>
    assertFails(updateDoc(doc(ctxFor('asker1'), 'users/asker1'), { positions: choir })));
  await check('a person CANNOT ask for a position on someone else\'s profile', () =>
    assertFails(updateDoc(doc(ctxFor('member1'), 'users/asker1'), { requestedPosition: { ministry: 'Youth', title: 'Leader' } })));
  await check('an Admin CAN approve a position', () =>
    assertSucceeds(updateDoc(doc(ctxFor('admin1'), 'users/asker1'), { positions: { youth: { ministry: 'Youth', title: 'Leader' } }, requestedPosition: deleteField() })));
  await check('finance CANNOT grant a position', () =>
    assertFails(updateDoc(doc(ctxFor('finance1'), 'users/leader2'), { positions: choir })));

  const leaderDoc = (extra = {}) => ({ name: 'Mary Banda', roles: ['elder'], positions: [{ ministry: 'Choir', title: 'Leader' }], updatedAt: serverTimestamp(), ...extra });
  await seedDoc('leaders/seed1', { name: 'Seed Leader', roles: ['pastor'], positions: [] });
  await seedDoc('leader_contacts/seed1', { phone: '260971234567', email: 'seed@test.com' });
  await check('any signed-in member CAN read the leaders directory', () =>
    assertSucceeds(getDocs(collection(ctxFor('member1'), 'leaders'))));
  await check('someone not signed in CANNOT read the leaders directory', () =>
    assertFails(getDocs(collection(testEnv.unauthenticatedContext().firestore(), 'leaders'))));
  await check('an Admin CAN write the directory', () =>
    assertSucceeds(setDoc(doc(ctxFor('admin1'), 'leaders/new1'), leaderDoc())));
  for (const who of ['member1', 'pastor1', 'finance1', 'secretariat1', 'leader1']) {
    await check(who + ' CANNOT write the directory', () =>
      assertFails(setDoc(doc(ctxFor(who), 'leaders/hack_' + who), leaderDoc())));
  }
  await check('a directory entry with a contact field in it is refused', () =>
    assertFails(setDoc(doc(ctxFor('admin1'), 'leaders/bad1'), leaderDoc({ email: 'x@test.com' }))));
  await check('an Admin CAN remove a directory entry', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('admin1'), 'leaders/new1'))));

  for (const who of ['elder1', 'deacon1', 'deaconess1', 'pastor1', 'secretariat1', 'finance1', 'hospitality1', 'oversight1', 'admin1', 'leader1']) {
    await check(who + ' CAN read leaders\' phone and email', () =>
      assertSucceeds(getDoc(doc(ctxFor(who), 'leader_contacts/seed1'))));
  }
  await check('a plain member CANNOT read leaders\' phone and email', () =>
    assertFails(getDoc(doc(ctxFor('plain1'), 'leader_contacts/seed1'))));
  await check('a plain member CANNOT list leaders\' phone and email', () =>
    assertFails(getDocs(collection(ctxFor('plain1'), 'leader_contacts'))));
  await check('someone not signed in CANNOT read leaders\' phone and email', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'leader_contacts/seed1'))));
  await check('an Admin CAN write a contact', () =>
    assertSucceeds(setDoc(doc(ctxFor('admin1'), 'leader_contacts/new1'), { phone: '260971234567', updatedAt: serverTimestamp() })));
  await check('a leader CANNOT write a contact', () =>
    assertFails(setDoc(doc(ctxFor('leader1'), 'leader_contacts/hack1'), { phone: '260971234567' })));
  await check('a contact with an extra field is refused', () =>
    assertFails(setDoc(doc(ctxFor('admin1'), 'leader_contacts/bad1'), { phone: '260971234567', role: 'admin' })));

  console.log('\n--- Ministry reports to the Pastor ---');
  const report = (uid, extra = {}) => ({
    authorUid: uid, authorName: 'Leader One', ministryKey: 'choir', ministry: 'Choir', position: 'Leader',
    period: ts('2026-11-22'), attendance: 24, summary: 'Rehearsed for the Christmas cantata.',
    challenges: '', needs: '', status: 'sent', createdAt: serverTimestamp(), ...extra,
  });
  const reports = (uid) => collection(ctxFor(uid), 'ministry_reports');
  const rRef = (uid, id) => doc(ctxFor(uid), 'ministry_reports/' + id);
  const seededReport = { ...report('leader1'), createdAt: ts('2026-11-23') };
  for (const id of ['mr_read', 'mr_edit', 'mr_review', 'mr_review2', 'mr_del', 'mr_admin_del', 'mr_pastor_del']) {
    await seedDoc('ministry_reports/' + id, seededReport);
  }
  await seedDoc('ministry_reports/mr_done', { ...seededReport, status: 'reviewed', pastorNote: 'Thank you', reviewedBy: 'Pastor', reviewedAt: ts('2026-11-24') });
  await seedDoc('ministry_reports/mr_done2', { ...seededReport, status: 'reviewed', pastorNote: 'Thank you', reviewedBy: 'Pastor', reviewedAt: ts('2026-11-24') });

  await check('a leader CAN send a report for their own ministry', () =>
    assertSucceeds(addDoc(reports('leader1'), report('leader1'))));
  await check('a ministry leader (a position, no church role) CAN add an event', () =>
    assertSucceeds(setDoc(doc(ctxFor('leader1'), 'events/by-ministry-leader'), { title: 'Choir practice', createdByUid: 'leader1' })));
  await check('a ministry leader CAN delete their own event', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('leader1'), 'events/by-ministry-leader'))));
  await check('a leader CANNOT report for a ministry they do not hold a position in', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { ministryKey: 'women-of-integrity', ministry: 'Women of Integrity', position: 'Secretary' }))));
  await check('a report CANNOT claim a different title than the one approved', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { position: 'Bishop' }))));
  await check('a report CANNOT be sent in someone else\'s name', () =>
    assertFails(addDoc(reports('leader2'), report('leader1'))));
  for (const who of ['member1', 'pastor1', 'elder1', 'finance1']) {
    await check(who + ' CANNOT send a report without a ministry position', () =>
      assertFails(addDoc(reports(who), report(who))));
  }
  await check('someone not signed in CANNOT send a report', () =>
    assertFails(addDoc(collection(testEnv.unauthenticatedContext().firestore(), 'ministry_reports'), report('leader1'))));
  await check('a report CANNOT be sent already reviewed', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { status: 'reviewed' }))));
  await check('a report CANNOT arrive with a Pastor\'s reply already on it', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { pastorNote: 'Approved' }))));
  await check('a report CANNOT have an empty summary', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { summary: '' }))));
  await check('a report CANNOT have a huge summary', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { summary: 'x'.repeat(4001) }))));
  await check('a report CANNOT have a negative attendance', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { attendance: -1 }))));
  await check('a report CANNOT carry extra fields', () =>
    assertFails(addDoc(reports('leader1'), report('leader1', { approved: true }))));

  await check('the author CAN read their own report', () =>
    assertSucceeds(getDoc(rRef('leader1', 'mr_read'))));
  await check('the author CAN list their own reports', () =>
    assertSucceeds(getDocs(query(reports('leader1'), where('authorUid', '==', 'leader1')))));
  for (const who of ['pastor1', 'admin1']) {
    await check(who + ' CAN read any report', () =>
      assertSucceeds(getDoc(rRef(who, 'mr_read'))));
    await check(who + ' CAN list every report', () =>
      assertSucceeds(getDocs(reports(who))));
  }
  for (const who of ['leader2', 'elder1', 'member1', 'finance1', 'oversight1', 'secretariat1']) {
    await check(who + ' CANNOT read another leader\'s report', () =>
      assertFails(getDoc(rRef(who, 'mr_read'))));
  }
  await check('another leader CANNOT list everyone\'s reports', () =>
    assertFails(getDocs(reports('leader2'))));

  await check('the author CAN correct a report that is not reviewed', () =>
    assertSucceeds(updateDoc(rRef('leader1', 'mr_edit'), { summary: 'Corrected', attendance: 30 })));
  await check('the author CANNOT correct a report after it is reviewed', () =>
    assertFails(updateDoc(rRef('leader1', 'mr_done'), { summary: 'Changed my mind' })));
  await check('the author CANNOT mark their own report reviewed', () =>
    assertFails(updateDoc(rRef('leader1', 'mr_edit'), { status: 'reviewed' })));
  await check('the author CANNOT write the Pastor\'s reply', () =>
    assertFails(updateDoc(rRef('leader1', 'mr_edit'), { pastorNote: 'Great work' })));
  await check('the author CANNOT move a report to another ministry', () =>
    assertFails(updateDoc(rRef('leader1', 'mr_edit'), { ministryKey: 'women-of-integrity', ministry: 'Women of Integrity' })));
  await check('another leader CANNOT correct a report', () =>
    assertFails(updateDoc(rRef('leader2', 'mr_edit'), { summary: 'Hijacked' })));

  await check('the Pastor CAN mark a report reviewed with a reply', () =>
    assertSucceeds(updateDoc(rRef('pastor1', 'mr_review'), { status: 'reviewed', pastorNote: 'Well done', reviewedBy: 'Pastor', reviewedAt: serverTimestamp() })));
  await check('the Pastor CAN update the reply later', () =>
    assertSucceeds(updateDoc(rRef('pastor1', 'mr_done'), { pastorNote: 'See me on Sunday' })));
  await check('an Admin CAN mark a report reviewed', () =>
    assertSucceeds(updateDoc(rRef('admin1', 'mr_review2'), { status: 'reviewed', reviewedBy: 'Admin', reviewedAt: serverTimestamp() })));
  await check('the Pastor CANNOT change what the leader wrote', () =>
    assertFails(updateDoc(rRef('pastor1', 'mr_edit'), { summary: 'Rewritten' })));
  for (const who of ['elder1', 'finance1', 'oversight1', 'secretariat1']) {
    await check(who + ' CANNOT review a report', () =>
      assertFails(updateDoc(rRef(who, 'mr_edit'), { status: 'reviewed', reviewedBy: who })));
  }

  await check('the author CAN withdraw a report that is not reviewed', () =>
    assertSucceeds(deleteDoc(rRef('leader1', 'mr_del'))));
  await check('the author CANNOT withdraw a report after it is reviewed', () =>
    assertFails(deleteDoc(rRef('leader1', 'mr_done2'))));
  await check('another leader CANNOT delete a report', () =>
    assertFails(deleteDoc(rRef('leader2', 'mr_pastor_del'))));
  await check('the Pastor CANNOT delete a report', () =>
    assertFails(deleteDoc(rRef('pastor1', 'mr_pastor_del'))));
  await check('an Admin CAN delete a report', () =>
    assertSucceeds(deleteDoc(rRef('admin1', 'mr_admin_del'))));

  console.log('\n--- Phone notification devices ---');
  const device = (uid, extra = {}) => ({ uid, updatedAt: serverTimestamp(), ...extra });
  const dev = (uid, id) => doc(ctxFor(uid), 'push_tokens/' + id);
  await seedDoc('push_tokens/tok_member2', { uid: 'member2', updatedAt: ts('2026-11-01') });
  await seedDoc('push_tokens/tok_old', { uid: 'member2', updatedAt: ts('2026-11-01') });
  await seedDoc('push_tokens/tok_del', { uid: 'member2', updatedAt: ts('2026-11-01') });

  await check('a person CAN register their own device', () =>
    assertSucceeds(setDoc(dev('member1', 'tok_member1'), device('member1'))));
  await check('a person CANNOT register a device under someone else\'s name', () =>
    assertFails(setDoc(dev('member1', 'tok_fake'), device('member2'))));
  await check('a device record CANNOT carry extra fields', () =>
    assertFails(setDoc(dev('member1', 'tok_extra'), device('member1', { role: 'admin' }))));
  await check('a device record CANNOT carry a made-up time', () =>
    assertFails(setDoc(dev('member1', 'tok_time'), device('member1', { updatedAt: ts('2020-01-01') }))));
  await check('someone not signed in CANNOT register a device', () =>
    assertFails(setDoc(doc(testEnv.unauthenticatedContext().firestore(), 'push_tokens/tok_anon'), device('member1'))));

  await check('a person CAN read their own device record', () =>
    assertSucceeds(getDoc(dev('member2', 'tok_member2'))));
  await check('a person CAN ask about a device that is not registered yet', () =>
    assertSucceeds(getDoc(dev('member1', 'tok_never_registered'))));
  await check('a person CANNOT read someone else\'s device record', () =>
    assertFails(getDoc(dev('member1', 'tok_member2'))));
  for (const who of ['pastor1', 'admin1', 'finance1']) {
    await check(who + ' CANNOT read other people\'s devices', () =>
      assertFails(getDoc(dev(who, 'tok_member2'))));
  }
  await check('a person CANNOT list every device', () =>
    assertFails(getDocs(collection(ctxFor('member1'), 'push_tokens'))));
  await check('a person CAN list their own devices', () =>
    assertSucceeds(getDocs(query(collection(ctxFor('member2'), 'push_tokens'), where('uid', '==', 'member2')))));

  await check('signing in on a phone another person used takes it over', () =>
    assertSucceeds(setDoc(dev('member1', 'tok_old'), device('member1'))));
  await check('a person CANNOT hand a device to someone else', () =>
    assertFails(updateDoc(dev('member1', 'tok_member1'), { uid: 'member2', updatedAt: serverTimestamp() })));

  await check('a person CANNOT remove someone else\'s device', () =>
    assertFails(deleteDoc(dev('member1', 'tok_del'))));
  await check('a person CAN remove their own device', () =>
    assertSucceeds(deleteDoc(dev('member2', 'tok_del'))));

  console.log('\n--- Sunday Service Report (secretariat) ---');
  // elder1 may have been given other roles earlier in this file, so use fresh people
  await seedDoc('users/sr_member', { role: 'member', email: 'sr_member@test.com' });
  await seedDoc('users/sr_elder', { role: 'elder', email: 'sr_elder@test.com' });
  const svc = (uid, extra = {}) => ({
    date: ts('2026-11-22'), serviceType: 'routine', openingPrayerBy: 'Elder Banda',
    intercessionBy: '', praisesBy: '', worshipBy: '', leadersOnDuty: ['Peter'], announcementsBy: '',
    exhortationBy: '', exhortationTitle: '', exhortationReading: '', preacher: 'Pastor',
    wordTitle: '', wordReading: '', wordSummary: 'Faith.', testimonies: [{ name: 'J', summary: 's' }],
    closingPrayerBy: '', men: 20, women: 30, children: 10, collections: { tithe: 800, seed: 50 },
    noticesBy: '', visitors: [], notices: [], specialOffering: [], nextWeekLeaders: [],
    secretaryName: 'Sec', treasurerName: '', elderName: '',
    enteredBy: 'Sec', enteredByUid: uid, createdAt: serverTimestamp(), ...extra,
  });
  const sRef = (uid, id) => doc(ctxFor(uid), 'service_reports/' + id);
  const sCol = (uid) => collection(ctxFor(uid), 'service_reports');
  const seededSvc = { ...svc('secretariat1'), createdAt: ts('2026-11-22') };
  for (const id of ['sv_read', 'sv_edit', 'sv_del', 'sv_del2']) {
    await seedDoc('service_reports/' + id, seededSvc);
  }

  await check('the secretariat CAN save a service report', () =>
    assertSucceeds(addDoc(sCol('secretariat1'), svc('secretariat1'))));
  await check('an admin CAN save a service report', () =>
    assertSucceeds(addDoc(sCol('admin1'), svc('admin1'))));
  await check('a report can be saved nearly empty, to be finished later', () =>
    assertSucceeds(addDoc(sCol('secretariat1'), {
      date: ts('2026-11-29'), serviceType: 'special', enteredBy: 'Sec',
      enteredByUid: 'secretariat1', createdAt: serverTimestamp(),
    })));
  for (const who of ['pastor1', 'finance1', 'oversight1', 'sr_member', 'sr_elder', 'hospitality1']) {
    await check(who + ' CANNOT write a service report', () =>
      assertFails(addDoc(sCol(who), svc(who))));
  }
  await check('someone not signed in CANNOT write a service report', () =>
    assertFails(addDoc(collection(testEnv.unauthenticatedContext().firestore(), 'service_reports'), svc('x'))));

  for (const who of ['secretariat1', 'admin1', 'pastor1', 'finance1', 'oversight1']) {
    await check(who + ' CAN read service reports', () =>
      assertSucceeds(getDoc(sRef(who, 'sv_read'))));
    await check(who + ' CAN list service reports', () =>
      assertSucceeds(getDocs(sCol(who))));
  }
  for (const who of ['sr_member', 'sr_elder', 'hospitality1']) {
    await check(who + ' CANNOT read a service report', () =>
      assertFails(getDoc(sRef(who, 'sv_read'))));
    await check(who + ' CANNOT list service reports', () =>
      assertFails(getDocs(sCol(who))));
  }

  await check('a report CANNOT be entered in someone else\'s name', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('admin1'))));
  await check('a report needs a real date', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { date: 'Sunday' }))));
  await check('a report CANNOT have a made-up service type', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { serviceType: 'secret' }))));
  await check('a report CANNOT carry extra fields', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { role: 'admin' }))));
  await check('a report CANNOT have a negative head count', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { men: -1 }))));
  await check('a report CANNOT have a head count written as text', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { women: 'many' }))));
  await check('a report CANNOT have collections of another kind', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { collections: { bribe: 5 } }))));
  await check('a report CANNOT have an enormous message', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { wordSummary: 'x'.repeat(6001) }))));
  await check('a report CANNOT have an enormous name', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { preacher: 'x'.repeat(121) }))));
  await check('a report CANNOT have more than 30 lines in a list', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { notices: Array(31).fill('n') }))));
  await check('a list CANNOT be written as something else', () =>
    assertFails(addDoc(sCol('secretariat1'), svc('secretariat1', { visitors: 'John' }))));

  await check('the secretariat CAN correct a report', () =>
    assertSucceeds(updateDoc(sRef('secretariat1', 'sv_edit'), { men: 25, updatedAt: serverTimestamp() })));
  await check('an admin CAN correct a report', () =>
    assertSucceeds(updateDoc(sRef('admin1', 'sv_edit'), { preacher: 'Pastor Mwale' })));
  await check('who first entered a report CANNOT be rewritten', () =>
    assertFails(updateDoc(sRef('admin1', 'sv_edit'), { enteredByUid: 'admin1' })));
  await check('when a report was first saved CANNOT be rewritten', () =>
    assertFails(updateDoc(sRef('secretariat1', 'sv_edit'), { createdAt: ts('2020-01-01') })));
  for (const who of ['pastor1', 'finance1', 'oversight1', 'sr_member']) {
    await check(who + ' CANNOT change a service report', () =>
      assertFails(updateDoc(sRef(who, 'sv_edit'), { men: 1 })));
  }
  await check('the secretariat CANNOT delete a report', () =>
    assertFails(deleteDoc(sRef('secretariat1', 'sv_del'))));
  await check('the pastor CANNOT delete a report', () =>
    assertFails(deleteDoc(sRef('pastor1', 'sv_del'))));
  await check('an admin CAN delete a report', () =>
    assertSucceeds(deleteDoc(sRef('admin1', 'sv_del2'))));

  await check('the secretariat still CANNOT see giving or income forms', async () => {
    await assertFails(getDocs(collection(ctxFor('secretariat1'), 'giving')));
    await assertFails(getDocs(collection(ctxFor('secretariat1'), 'income_forms')));
  });

  console.log('\n--- Asking for several church roles ---');
  const signUp = (uid, extra = {}) =>
    setDoc(doc(ctxFor(uid), 'users/' + uid), { role: 'member', email: uid + '@test.com', ...extra });
  await seedDoc('users/many_later', { role: 'member', email: 'many_later@test.com' });
  await seedDoc('users/many_wait', { role: 'member', email: 'many_wait@test.com', requestedRoles: ['elder', 'finance'] });

  await check('sign-up CAN ask for several roles, and is still only a member', async () => {
    await assertSucceeds(signUp('many1', { requestedRoles: ['elder', 'finance', 'secretariat'] }));
    await assertFails(getDocs(collection(ctxFor('many1'), 'giving')));
    await assertFails(getDocs(collection(ctxFor('many1'), 'service_reports')));
  });
  await check('sign-up CANNOT slip Admin into the list', () =>
    assertFails(signUp('many2', { requestedRoles: ['elder', 'admin'] })));
  await check('sign-up CANNOT ask for a made-up role', () =>
    assertFails(signUp('many3', { requestedRoles: ['bishop'] })));
  await check('the list of roles asked for must be a list', () =>
    assertFails(signUp('many4', { requestedRoles: 'elder' })));
  await check('the list of roles asked for cannot be padded out', () =>
    assertFails(signUp('many5', { requestedRoles: Array(9).fill('elder') })));
  await check('sign-up CANNOT ask for roles and hold them too', () =>
    assertFails(signUp('many6', { requestedRoles: ['finance'], roles: ['finance'] })));

  await check('a person CAN ask for more roles later', () =>
    assertSucceeds(updateDoc(doc(ctxFor('many_later'), 'users/many_later'), { requestedRoles: ['secretariat', 'elder'] })));
  await check('asking later CANNOT include Admin', () =>
    assertFails(updateDoc(doc(ctxFor('many_later'), 'users/many_later'), { requestedRoles: ['admin'] })));
  await check('a person CANNOT grant themselves a role while asking', () =>
    assertFails(updateDoc(doc(ctxFor('many_later'), 'users/many_later'), { requestedRoles: ['elder'], roles: ['elder'] })));
  await check('a person CANNOT ask on someone else\'s profile', () =>
    assertFails(updateDoc(doc(ctxFor('many_later'), 'users/many_wait'), { requestedRoles: ['pastor'] })));
  for (const who of ['finance1', 'secretariat1', 'pastor1']) {
    await check(who + ' CANNOT approve someone\'s role', () =>
      assertFails(updateDoc(doc(ctxFor(who), 'users/many_wait'), { roles: ['elder'], requestedRoles: ['finance'] })));
  }
  await check('an Admin CAN approve one role and leave another waiting', () =>
    assertSucceeds(updateDoc(doc(ctxFor('admin1'), 'users/many_wait'), { roles: ['elder'], requestedRoles: ['finance'] })));
  await check('having Elder approved does not open the money records', () =>
    assertFails(getDocs(collection(ctxFor('many_wait'), 'giving'))));

  console.log('\n--- One person holding several roles gets all of them at once ---');
  await seedDoc('users/triple1', { email: 'triple1@test.com', roles: ['elder', 'finance', 'secretariat'] });
  await check('as Finance: reads and records giving', async () => {
    await assertSucceeds(getDocs(collection(ctxFor('triple1'), 'giving')));
    await assertSucceeds(setDoc(doc(ctxFor('triple1'), 'giving/triple_g'), { memberName: 'T', amount: 10 }));
  });
  await check('as Secretariat: writes a service report and keeps the directory', async () => {
    await assertSucceeds(setDoc(doc(ctxFor('triple1'), 'service_reports/triple_s'),
      { date: ts('2026-11-29'), serviceType: 'routine', enteredByUid: 'triple1' }));
    await assertSucceeds(getDocs(collection(ctxFor('triple1'), 'members')));
  });
  await check('as Elder: reads leaders\' contacts and records attendance', async () => {
    await assertSucceeds(getDocs(collection(ctxFor('triple1'), 'leader_contacts')));
    await assertSucceeds(setDoc(doc(ctxFor('triple1'), 'attendance/triple_a'), { count: 10 }));
  });
  await check('and still CANNOT do what none of the three allows (change roles)', () =>
    assertFails(updateDoc(doc(ctxFor('triple1'), 'users/many_wait'), { roles: ['finance'] })));

  console.log('\n--- Changing your own details ---');
  await seedDoc('users/ed_leader', { name: 'Old Name', role: 'member', roles: ['elder'], email: 'ed_leader@test.com' });
  await seedDoc('users/ed_other', { name: 'Other', roles: ['deacon'], email: 'ed_other@test.com' });
  await seedDoc('users/ed_member', { name: 'Plain', role: 'member', email: 'ed_member@test.com' });
  await seedDoc('users/ed_unlisted', { name: 'Unlisted', roles: ['elder'], email: 'ed_unlisted@test.com' });
  const listed = (name) => ({ name, roles: ['elder'], positions: [] });
  await seedDoc('leaders/ed_leader', listed('Old Name'));
  await seedDoc('leaders/ed_other', listed('Other'));
  const me = (uid) => doc(ctxFor(uid), 'users/' + uid);

  await check('a person CAN change their own name and contact number', () =>
    assertSucceeds(updateDoc(me('ed_member'), { name: 'New Plain', phone: '260971234567' })));
  await check('a person CAN remove their contact number', () =>
    assertSucceeds(updateDoc(me('ed_member'), { phone: deleteField() })));
  await check('a contact number CANNOT have letters', () =>
    assertFails(updateDoc(me('ed_member'), { phone: '09abc' })));
  await check('a contact number CANNOT be very long', () =>
    assertFails(updateDoc(me('ed_member'), { phone: '1'.repeat(16) })));
  await check('a name CANNOT be blank', () =>
    assertFails(updateDoc(me('ed_member'), { name: '' })));
  await check('a name CANNOT be enormous', () =>
    assertFails(updateDoc(me('ed_member'), { name: 'x'.repeat(101) })));
  await check('a name CANNOT be something other than text', () =>
    assertFails(updateDoc(me('ed_member'), { name: 5 })));
  await check('how someone logs in CANNOT be changed from the profile', async () => {
    await assertFails(updateDoc(me('ed_member'), { email: 'finance1@test.com' }));
    await assertFails(updateDoc(me('ed_member'), { loginKind: 'phone' }));
  });
  await check('a person CANNOT change someone else\'s number', () =>
    assertFails(updateDoc(doc(ctxFor('ed_member'), 'users/ed_leader'), { phone: '260971234567' })));
  await check('a role CANNOT be slipped in with a new number', () =>
    assertFails(updateDoc(me('ed_member'), { phone: '260971234567', roles: ['admin'] })));

  await check('a listed leader CAN save name, number, directory and contact together', () => {
    const db = ctxFor('ed_leader');
    const batch = writeBatch(db);
    batch.update(doc(db, 'users/ed_leader'), { name: 'New Name', phone: '260966111222' });
    batch.update(doc(db, 'leaders/ed_leader'), { name: 'New Name', updatedAt: serverTimestamp() });
    batch.set(doc(db, 'leader_contacts/ed_leader'), { phone: '260966111222', email: 'ed_leader@test.com', updatedAt: serverTimestamp() });
    return assertSucceeds(batch.commit());
  });
  await check('the directory CANNOT show a different name from the profile', () =>
    assertFails(updateDoc(doc(ctxFor('ed_leader'), 'leaders/ed_leader'), { name: 'Bishop', updatedAt: serverTimestamp() })));
  await check('a leader CANNOT give themselves a role in the directory', () =>
    assertFails(updateDoc(doc(ctxFor('ed_leader'), 'leaders/ed_leader'), { roles: ['pastor'] })));
  await check('a leader CANNOT change another leader\'s directory entry', () =>
    assertFails(updateDoc(doc(ctxFor('ed_leader'), 'leaders/ed_other'), { name: 'New Name', updatedAt: serverTimestamp() })));
  await check('a leader CANNOT add themselves to the directory', () =>
    assertFails(setDoc(doc(ctxFor('ed_unlisted'), 'leaders/ed_unlisted'), { ...listed('Unlisted'), updatedAt: serverTimestamp() })));
  await check('a leader CANNOT remove a directory entry', () =>
    assertFails(deleteDoc(doc(ctxFor('ed_leader'), 'leaders/ed_leader'))));

  await check('a published number CANNOT differ from the one on the profile', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_contacts/ed_leader'), { phone: '260955000000' })));
  await check('a leader CANNOT publish someone else\'s email as theirs', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_contacts/ed_leader'), { phone: '260966111222', email: 'pastor1@test.com' })));
  await check('a leader CANNOT write another leader\'s contact', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_contacts/ed_other'), { phone: '260966111222' })));
  await check('a plain member CANNOT publish a contact', () =>
    assertFails(setDoc(doc(ctxFor('ed_member'), 'leader_contacts/ed_member'), { email: 'ed_member@test.com' })));
  await check('a leader CAN take their own contact down', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('ed_leader'), 'leader_contacts/ed_leader'))));
  await seedDoc('leader_contacts/ed_other', { phone: '260971234567' });
  await check('a leader CANNOT delete another leader\'s contact', () =>
    assertFails(deleteDoc(doc(ctxFor('ed_leader'), 'leader_contacts/ed_other'))));

  console.log('\n--- Leaders phone numbers, for every member ---');
  await seedDoc('leader_numbers/ed_other', { phone: '260971234567' });
  await check('a plain member CAN read leaders numbers', () =>
    assertSucceeds(getDocs(collection(ctxFor('plain1'), 'leader_numbers'))));
  await check('someone not signed in CANNOT read leaders numbers', () =>
    assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'leader_numbers/ed_other'))));
  await check('a leader CAN publish their own profile number', () =>
    assertSucceeds(setDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_leader'), { phone: '260966111222', updatedAt: serverTimestamp() })));
  await check('a number that differs from the profile is refused', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_leader'), { phone: '260955000000', updatedAt: serverTimestamp() })));
  await check('an email CANNOT be added to a number entry', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_leader'), { phone: '260966111222', email: 'ed_leader@test.com' })));
  await check('a leader CANNOT write another leaders number', () =>
    assertFails(setDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_other'), { phone: '260966111222' })));
  await check('a plain member CANNOT publish a number', () =>
    assertFails(setDoc(doc(ctxFor('ed_member'), 'leader_numbers/ed_member'), { phone: '260966111222' })));
  await check('an Admin CAN write a number', () =>
    assertSucceeds(setDoc(doc(ctxFor('admin1'), 'leader_numbers/ed_other'), { phone: '260971234567', updatedAt: serverTimestamp() })));
  await check('a number that is not digits is refused', () =>
    assertFails(setDoc(doc(ctxFor('admin1'), 'leader_numbers/bad1'), { phone: 'call me', updatedAt: serverTimestamp() })));
  await check('a leader CAN take their own number down', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_leader'))));
  await check('a leader CANNOT delete another leaders number', () =>
    assertFails(deleteDoc(doc(ctxFor('ed_leader'), 'leader_numbers/ed_other'))));
  await check('sign-up with an email CAN include a contact number', () =>
    assertSucceeds(setDoc(doc(ctxFor('ed_new'), 'users/ed_new'),
      { role: 'member', email: 'ed_new@test.com', phone: '260971234567', requestedRoles: ['elder'] })));

  console.log('\n--- The Pastor sharing a prayer request ---');
  for (const [uid, role] of [['ps_pastor', 'pastor'], ['ps_elder', 'elder'], ['ps_deacon', 'deacon'], ['ps_deaconess', 'deaconess'], ['ps_sec', 'secretariat'], ['ps_fin', 'finance'], ['ps_admin', 'admin'], ['ps_member', 'member'], ['ps_author', 'member']]) {
    await seedDoc('users/' + uid, { email: uid + '@test.com', roles: [role] });
  }
  const psReq = (extra = {}) => ({ userId: 'ps_author', userName: 'Author', request: 'Pray for me', status: 'pending', audience: 'pastor', ...extra });
  const prDoc = (uid, id) => doc(ctxFor(uid), 'prayer_requests/' + id);
  const prCol = (uid) => collection(ctxFor(uid), 'prayer_requests');
  await seedDoc('prayer_requests/ps_ok', psReq({ mayShare: true }));
  await seedDoc('prayer_requests/ps_ok2', psReq({ mayShare: true }));
  await seedDoc('prayer_requests/ps_no', psReq({ mayShare: false }));
  await seedDoc('prayer_requests/ps_old', psReq()); // written before the box existed
  await seedDoc('prayer_requests/ps_e', psReq({ mayShare: true, sharedWith: 'elders', sharedAt: ts('2026-11-28') }));
  await seedDoc('prayer_requests/ps_l', psReq({ mayShare: true, sharedWith: 'leaders', sharedAt: ts('2026-11-28') }));
  const shareWith = (to) => ({ sharedWith: to, sharedAt: serverTimestamp() });

  await check('a request CAN be written allowing sharing, or not', async () => {
    await assertSucceeds(addDoc(prCol('ps_author'), psReq({ mayShare: true })));
    await assertSucceeds(addDoc(prCol('ps_author'), psReq({ mayShare: false })));
    await assertSucceeds(addDoc(prCol('ps_author'), psReq()));
  });
  await check('a request CANNOT be written already shared', () =>
    assertFails(addDoc(prCol('ps_author'), psReq({ mayShare: true, sharedWith: 'leaders' }))));
  await check('the permission must be a yes or no', () =>
    assertFails(addDoc(prCol('ps_author'), psReq({ mayShare: 'yes' }))));

  await check('the Pastor CAN share an allowed request with the Elders', () =>
    assertSucceeds(updateDoc(prDoc('ps_pastor', 'ps_ok'), shareWith('elders'))));
  await check('the Pastor CAN share an allowed request with the leaders', () =>
    assertSucceeds(updateDoc(prDoc('ps_pastor', 'ps_ok2'), shareWith('leaders'))));
  await check('the Pastor CANNOT share a request its writer did not allow', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_no'), shareWith('elders'))));
  await check('the Pastor CANNOT share a request written before the box existed', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_old'), shareWith('leaders'))));
  await check('the Pastor CANNOT allow sharing on the writer\'s behalf', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_no'), { mayShare: true, ...shareWith('elders') })));
  await check('it CANNOT be shared with anyone else', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_ok'), shareWith('everyone'))));
  await check('the time of sharing CANNOT be made up', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_ok'), { sharedWith: 'leaders', sharedAt: ts('2020-01-01') })));
  await check('the Pastor CANNOT reword a request while sharing it', () =>
    assertFails(updateDoc(prDoc('ps_pastor', 'ps_ok'), { ...shareWith('leaders'), request: 'changed' })));
  for (const who of ['ps_elder', 'ps_deacon', 'ps_sec', 'ps_fin', 'ps_admin', 'ps_member']) {
    await check(who + ' CANNOT share a request', () =>
      assertFails(updateDoc(prDoc(who, 'ps_ok'), shareWith('leaders'))));
  }

  await check('an Elder CAN read one shared with the Elders', () =>
    assertSucceeds(getDoc(prDoc('ps_elder', 'ps_e'))));
  for (const who of ['ps_elder', 'ps_deacon', 'ps_deaconess']) {
    await check(who + ' CAN read one shared with the leaders', () =>
      assertSucceeds(getDoc(prDoc(who, 'ps_l'))));
  }
  for (const who of ['ps_deacon', 'ps_deaconess']) {
    await check(who + ' CANNOT read one shared with the Elders only', () =>
      assertFails(getDoc(prDoc(who, 'ps_e'))));
  }
  for (const who of ['ps_member', 'ps_sec', 'ps_fin', 'ps_admin']) {
    await check(who + ' CANNOT read a shared request', async () => {
      await assertFails(getDoc(prDoc(who, 'ps_l')));
      await assertFails(getDoc(prDoc(who, 'ps_e')));
    });
  }
  await check('an Elder CANNOT read a request that is not shared', async () => {
    await assertFails(getDoc(prDoc('ps_elder', 'ps_no')));
    await assertFails(getDoc(prDoc('ps_elder', 'ps_old')));
  });
  await check('the app\'s list for an Elder works', () =>
    assertSucceeds(getDocs(query(prCol('ps_elder'), where('sharedWith', 'in', ['elders', 'leaders'])))));
  await check('the app\'s list for a Deacon works', () =>
    assertSucceeds(getDocs(query(prCol('ps_deacon'), where('sharedWith', 'in', ['leaders'])))));
  await check('a Deacon CANNOT list what is only for Elders', () =>
    assertFails(getDocs(query(prCol('ps_deacon'), where('sharedWith', 'in', ['elders', 'leaders'])))));
  await check('a member CANNOT list shared requests', () =>
    assertFails(getDocs(query(prCol('ps_member'), where('sharedWith', 'in', ['leaders'])))));
  await check('someone a request is shared with CANNOT change or delete it', async () => {
    await assertFails(updateDoc(prDoc('ps_elder', 'ps_e'), { status: 'answered' }));
    await assertFails(updateDoc(prDoc('ps_elder', 'ps_e'), { request: 'changed' }));
    await assertFails(updateDoc(prDoc('ps_elder', 'ps_e'), { sharedWith: 'leaders' }));
    await assertFails(deleteDoc(prDoc('ps_elder', 'ps_e')));
  });
  await check('the Pastor CAN still mark a shared request answered', () =>
    assertSucceeds(updateDoc(prDoc('ps_pastor', 'ps_e'), { status: 'answered' })));

  await check('the writer CANNOT share it themselves', () =>
    assertFails(updateDoc(prDoc('ps_author', 'ps_ok'), { sharedWith: 'leaders', mayShare: true, sharedAt: serverTimestamp() })));
  await check('the writer CANNOT widen who it is shared with', () =>
    assertFails(updateDoc(prDoc('ps_author', 'ps_e'), { sharedWith: 'leaders' })));
  await check('the writer CANNOT withdraw permission but leave it shared', () =>
    assertFails(updateDoc(prDoc('ps_author', 'ps_l'), { mayShare: false })));
  await check('the writer CAN correct the wording of a shared request', () =>
    assertSucceeds(updateDoc(prDoc('ps_author', 'ps_l'), { request: 'Pray for my healing' })));
  await check('the writer CAN allow sharing later on an older request', () =>
    assertSucceeds(updateDoc(prDoc('ps_author', 'ps_old'), { mayShare: true })));
  await check('the writer CAN withdraw permission, and sharing stops at once', async () => {
    await assertSucceeds(updateDoc(prDoc('ps_author', 'ps_l'), { mayShare: false, sharedWith: deleteField(), sharedAt: deleteField() }));
    await assertFails(getDoc(prDoc('ps_deacon', 'ps_l')));
  });
  await check('the Pastor CAN stop sharing, and the Elders lose access', async () => {
    await assertSucceeds(updateDoc(prDoc('ps_pastor', 'ps_ok'), { sharedWith: deleteField(), sharedAt: deleteField() }));
    await assertFails(getDoc(prDoc('ps_elder', 'ps_ok')));
  });

  console.log('\n--- Members editing and deleting their own prayer requests ---');
  await seedUser('member3', 'member');
  const prayer = (uid) => ({ userId: uid, userName: uid, request: 'original', status: 'pending' });
  await seedDoc('prayer_requests/own2', prayer('member2'));
  await seedDoc('prayer_requests/own3', prayer('member3'));
  await seedDoc('prayer_requests/own4', prayer('member2'));
  await check('owner CAN edit the wording of their own request', () =>
    assertSucceeds(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { request: 'reworded' })));
  await check('owner CAN mark their own request answered', () =>
    assertSucceeds(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { status: 'answered' })));
  await check('owner CANNOT set an invalid status', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { status: 'hacked' })));
  await check('owner CANNOT blank the request', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { request: '' })));
  await check('owner CANNOT make the request enormous', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { request: 'x'.repeat(2001) })));
  await check('owner CANNOT reassign the request to someone else', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { userId: 'member3' })));
  await check('owner CANNOT change other fields', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own2'), { userName: 'someone else' })));
  await check('a member CANNOT edit another member\'s request', () =>
    assertFails(updateDoc(doc(ctxFor('member2'), 'prayer_requests/own3'), { request: 'defaced' })));
  await check('a member CANNOT delete another member\'s request', () =>
    assertFails(deleteDoc(doc(ctxFor('member2'), 'prayer_requests/own3'))));
  await check('owner CAN delete their own request', () =>
    assertSucceeds(deleteDoc(doc(ctxFor('member2'), 'prayer_requests/own4'))));
  await check(OPEN ? 'a leader CAN still delete any request' : 'the pastor CAN delete any request', () =>
    assertSucceeds(deleteDoc(doc(ctxFor(OPEN ? 'elder1' : 'pastor1'), 'prayer_requests/own3'))));
  await check('anonymous CANNOT edit a request', () =>
    assertFails(updateDoc(doc(testEnv.unauthenticatedContext().firestore(), 'prayer_requests/own2'), { request: 'x' })));

  await testEnv.cleanup();

  console.log(`\n${passed} passed, ${failed} failed`);
  process.exit(failed > 0 ? 1 : 0);
}

main().catch((e) => {
  console.error('Test run crashed:', e);
  process.exit(1);
});
