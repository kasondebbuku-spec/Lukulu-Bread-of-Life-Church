'use strict';

// What the handlers need, built from the host's settings: Firestore, Messaging
// and the sign-in check. The key that lets it send is kept only in the host's
// settings, in the environment variable FIREBASE_SERVICE_ACCOUNT. It is never
// written in this repository.

const PROJECT_ID = 'kasonde-bbuku';

let cached;

/** What the handler needs, or null while the key is missing or is not ours. */
function dependencies() {
  if (cached !== undefined) return cached;
  let account;
  try {
    account = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT || '');
  } catch (_) {
    // Never print what was in the variable: it is the key.
    console.error('FIREBASE_SERVICE_ACCOUNT is missing or is not the whole key file');
    return (cached = null);
  }
  if (!account || account.project_id !== PROJECT_ID) {
    console.error(`FIREBASE_SERVICE_ACCOUNT is not a key for ${PROJECT_ID}`);
    return (cached = null);
  }
  const { initializeApp, cert } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  const { getFirestore } = require('firebase-admin/firestore');
  const { getMessaging } = require('firebase-admin/messaging');
  const app = initializeApp({ credential: cert(account) });
  const auth = getAuth(app);
  return (cached = {
    db: getFirestore(app),
    messaging: getMessaging(app),
    verifyIdToken: (token) => auth.verifyIdToken(token),
    log: (line) => console.log(line),
  });
}

module.exports = { dependencies };
