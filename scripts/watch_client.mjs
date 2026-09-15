#!/usr/bin/env node
// Regenerate the TypeScript client whenever the running API's OpenAPI document
// changes.
//
// `make dev` rebuilds and restarts the API on every backend edit, so polling the
// server's `/openapi.json` is the cheapest way to notice a contract change: it
// tracks exactly what the server serves and needs no second Dune build, so it
// cannot clash with the API watcher's build directory. Vite then picks up the
// rewritten `client/src/generated` files through its own watcher.
//
// Node is already required for the UI; this has no other dependencies.

import { spawnSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const host = process.env.INTERFACE || '127.0.0.1';
const port = process.env.PORT || '8080';
const specUrl = `http://${host}:${port}/openapi.json`;
const specPath = resolve(root, 'openapi.json');
const pollMs = 1000;

// Compare the document's content, not its formatting: the Dune exporter writes
// pretty JSON and the server route writes compact JSON, and a formatting-only
// difference must not trigger a regeneration.
const normalize = (text) => {
  try {
    return JSON.stringify(JSON.parse(text));
  } catch {
    return text;
  }
};

let last = null;
try {
  last = normalize(readFileSync(specPath, 'utf8'));
} catch {
  // No exported document yet; the first successful poll will create it.
}

const log = (message) => console.error(`watch_client: ${message}`);

const regenerate = (spec) => {
  try {
    writeFileSync(specPath, `${JSON.stringify(JSON.parse(spec), null, 2)}\n`);
  } catch (error) {
    log(`ignoring malformed OpenAPI document (${error.message})`);
    return;
  }
  log('contract changed, regenerating the TypeScript client...');
  const result = spawnSync('npm', ['run', 'generate:client'], {
    cwd: resolve(root, 'client'),
    stdio: 'inherit',
  });
  if (result.status === 0) {
    log('client regenerated');
  } else {
    log('client generation failed; keeping the previous client');
  }
};

const stop = () => process.exit(0);
process.on('SIGINT', stop);
process.on('SIGTERM', stop);

log(`watching ${specUrl}`);
for (;;) {
  try {
    const response = await fetch(specUrl, { signal: AbortSignal.timeout(2000) });
    if (response.ok) {
      const spec = await response.text();
      const normalized = normalize(spec);
      if (normalized !== last) {
        last = normalized;
        regenerate(spec);
      }
    }
  } catch {
    // The API is not up yet or is mid-restart; try again on the next tick.
  }
  await new Promise((resolve) => setTimeout(resolve, pollMs));
}
