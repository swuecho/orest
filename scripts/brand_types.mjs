#!/usr/bin/env node
// Brand the generated TypeScript id aliases.
//
// The framework marks a scalar with `x-brand: true` (the ppx [@openapi.brand] attribute
// or Scalar_codec.brand), and hey-api emits a named alias for it. Rewriting that alias to
// an intersection makes the id nominal everywhere it is used — DTO fields and SDK path
// parameters — without touching the rest of the generated client. A run is idempotent,
// and a fresh `openapi-ts` run resets the aliases, so this always runs after generation.

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const spec = JSON.parse(readFileSync(resolve(root, 'openapi.json'), 'utf8'));
const typesPath = resolve(root, 'client/src/generated/types.gen.ts');

const names = Object.entries(spec.components?.schemas ?? {})
  .filter(([, schema]) => schema && schema['x-brand'] === true)
  .map(([name]) => name)
  .sort();

let source = readFileSync(typesPath, 'utf8');
let branded = 0;
for (const name of names) {
  const pattern = new RegExp(`export type ${name} = string;`, 'g');
  if (pattern.test(source)) {
    source = source.replace(
      pattern,
      `export type ${name} = string & { readonly __brand: '${name}' };`,
    );
    branded += 1;
  }
}
writeFileSync(typesPath, source);
console.error(`brand_types: branded ${branded} of ${names.length} id aliases`);
