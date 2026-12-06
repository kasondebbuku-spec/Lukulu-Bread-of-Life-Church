'use strict';

// The address the app calls (Vercel serves this file at /api/notify). The key
// that lets it send is kept only in the host's settings, in the environment
// variable FIREBASE_SERVICE_ACCOUNT. It is never written in this repository.

const { serve } = require('../lib/http');

const { dependencies } = require('../lib/deps');

module.exports = async function notify(req, res) {
  let deps = null;
  try {
    deps = dependencies();
  } catch (e) {
    console.error('could not start', e && e.message);
  }
  return serve(req, res, deps);
};
