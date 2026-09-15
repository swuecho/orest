#!/usr/bin/env node
// Brand the generated TypeScript id aliases, in both the model and Zod layers.
//
// The framework marks a scalar with `x-brand: true` (the ppx [@openapi.brand] attribute
// or Scalar_codec.brand), and hey-api emits a named alias for it. Rewriting the alias to
// an intersection makes the id nominal everywhere it is used — DTO fields and SDK path
// parameters — without touching the rest of the generated client. The Zod alias is
// rewritten to cast its output, so `zProjectId.parse(value)` yields a `ProjectId` and a
// validated payload can flow into the branded types. A run is idempotent, and a fresh
// `openapi-ts` run resets the aliases, so this always runs after generation.

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const spec = JSON.parse(readFileSync(resolve(root, 'openapi.json'), 'utf8'));
const typesPath = resolve(root, 'client/src/generated/types.gen.ts');
const zodPath = resolve(root, 'client/src/generated/zod.gen.ts');

const fail = (message) => {
  console.error(`brand_types: ${message}`);
  process.exit(1);
};

const names = Object.entries(spec.components?.schemas ?? {})
  .filter(([, schema]) => schema && schema['x-brand'] === true)
  .map(([name]) => name)
  .sort();

if (names.length === 0) {
  fail('the contract declares no x-brand components');
}

// The model alias becomes nominal. Reading it back after the rewrite is what makes a
// hey-api formatting change fail loudly instead of silently dropping the brand.
let types = readFileSync(typesPath, 'utf8');
for (const name of names) {
  types = types.replace(
    new RegExp(`export type ${name} = string;`, 'g'),
    `export type ${name} = string & { readonly __brand: '${name}' };`,
  );
}
const missingTypes = names.filter(
  (name) => !types.includes(`export type ${name} = string & { readonly __brand: '${name}' };`),
);
if (missingTypes.length > 0) {
  fail(`types.gen.ts has no alias for: ${missingTypes.join(', ')}`);
}
writeFileSync(typesPath, types);

// The Zod alias keeps validating a string but types its output as the branded id, so a
// schema-validated payload is assignable to the generated models.
let zod = readFileSync(zodPath, 'utf8');
for (const name of names) {
  zod = zod.replace(
    new RegExp(`export const z${name} = z\\.string\\(\\);`, 'g'),
    `export const z${name} = z.string().transform((value) => value as ${name});`,
  );
}
const missingZod = names.filter(
  (name) => !zod.includes(`export const z${name} = z.string().transform((value) => value as ${name});`),
);
if (missingZod.length > 0) {
  fail(`zod.gen.ts has no alias for: ${missingZod.join(', ')}`);
}
if (!zod.includes("from './types.gen.js'")) {
  zod = zod.replace(
    "import * as z from 'zod';\n",
    `import * as z from 'zod';\nimport type { ${names.join(', ')} } from './types.gen.js';\n`,
  );
}
writeFileSync(zodPath, zod);

console.error(`brand_types: branded ${names.length} id aliases in types.gen.ts and zod.gen.ts`);
