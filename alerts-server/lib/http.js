'use strict';

// Turns a Node web request into a call to the handler, and sends back its answer.

const { handle } = require('./handler');

async function serve(req, res, deps) {
  let body;
  try {
    // Hosts differ: some have already read the JSON, some hand over text.
    body = typeof req.body === 'string' ? JSON.parse(req.body) : req.body;
  } catch (_) {
    body = undefined;
  }
  const out = await handle(
    {
      method: req.method,
      origin: req.headers.origin,
      authorization: req.headers.authorization,
      body,
    },
    deps,
  );
  for (const [name, value] of Object.entries(out.headers)) res.setHeader(name, value);
  res.statusCode = out.status;
  if (out.body === null) return res.end();
  res.setHeader('Content-Type', 'application/json');
  return res.end(JSON.stringify(out.body));
}

module.exports = { serve };
