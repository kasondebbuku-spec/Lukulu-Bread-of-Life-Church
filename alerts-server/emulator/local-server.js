'use strict';

// The alerts server running against the local Firebase emulators, for checking
// it with the real app code. Sign-ins and the database are the emulators';
// only the last step, handing a message to Google for delivery, is stood in for.
// Never used when hosted.
//
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//     node emulator/local-server.js
//
// POST /test/seed {"uid": "..."} sets up that account and some other people.
// GET  /test/log  lists what was asked and what would have been sent.

const http = require('node:http');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { serve } = require('../lib/http');
const { APP_ORIGINS } = require('../lib/handler');

if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error('Run this only against the emulators.');
}

const app = initializeApp({ projectId: 'demo-church-access' });
const db = getFirestore(app);
const auth = getAuth(app);
const record = [];

const deps = {
  db,
  messaging: {
    async sendEachForMulticast(payload) {
      record.push({ sentTo: payload.tokens.map((t) => t.slice(6)).sort(), ...payload.notification });
      return { successCount: payload.tokens.length, responses: payload.tokens.map(() => ({ success: true })) };
    },
  },
  verifyIdToken: (t) => auth.verifyIdToken(t),
  log: (line) => record.push({ line }),
};

const OTHERS = {
  elder2: { name: 'Elder Two', roles: ['elder'] },
  deacon2: { name: 'Deacon Two', roles: ['deacon'] },
  pastor2: { name: 'Pastor Two', roles: ['pastor'] },
  admin2: { name: 'Admin Two', roles: ['admin'] },
  member2: { name: 'Member Two', role: 'member' },
};

async function seed(uid) {
  const batch = db.batch();
  batch.set(db.collection('users').doc(uid), {
    name: 'E2E Leader',
    roles: ['finance', 'pastor', 'secretariat', 'admin'],
    positions: { choir: { ministry: 'Choir', title: 'Leader' } },
  }, { merge: true });
  batch.set(db.collection('push_tokens').doc(`phone-${uid}`), { uid });
  for (const [id, profile] of Object.entries(OTHERS)) {
    batch.set(db.collection('users').doc(id), profile);
    batch.set(db.collection('push_tokens').doc(`phone-${id}`), { uid: id });
  }
  await batch.commit();
}

function readBody(req) {
  return new Promise((resolve) => {
    let text = '';
    req.on('data', (c) => { text += c; });
    req.on('end', () => resolve(text));
  });
}

http.createServer(async (req, res) => {
  const origin = req.headers.origin;
  const local = /^http:\/\/(localhost|127\.0\.0\.1):\d+$/.test(origin || '');
  req.body = (await readBody(req)) || undefined;

  if (req.url.startsWith('/test/')) {
    if (local) {
      res.setHeader('Access-Control-Allow-Origin', origin);
      res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
    }
    if (req.method === 'POST' && req.url === '/test/seed') {
      await seed(JSON.parse(req.body).uid);
      return res.end('{}');
    }
    res.setHeader('Content-Type', 'application/json');
    return res.end(req.method === 'GET' ? JSON.stringify(record) : '');
  }

  // The app under test is served locally: let the handler see it as the app,
  // and let the browser accept the answer.
  if (local) {
    req.headers.origin = APP_ORIGINS[0];
    const setHeader = res.setHeader.bind(res);
    res.setHeader = (name, value) =>
      setHeader(name, name === 'Access-Control-Allow-Origin' ? origin : value);
  }
  const ask = typeof req.body === 'string' ? req.body : '';
  await serve(req, res, deps);
  if (req.method === 'POST') record.push({ asked: ask, status: res.statusCode });
}).listen(8780, '127.0.0.1', () => console.log('alerts server (emulator) on 8780'));
