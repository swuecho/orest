#!/usr/bin/env node
// Generate typed URL builders, one per operation, from the contract.
//
// Each builder's parameters take the branded id types the OpenAPI marks with
// `x-brand: true`, so an operation that needs a ProjectId cannot be handed a UserId.
// The generated SDK builds these URLs internally; this module is for a caller that needs
// the URL itself (a link, a redirect, a hand-written fetch, a test).

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const spec = JSON.parse(readFileSync(resolve(root, 'openapi.json'), 'utf8'));
const outPath = resolve(root, 'client/src/generated/routes.gen.ts');

const brands = Object.entries(spec.components?.schemas ?? {})
  .filter(([, schema]) => schema && schema['x-brand'] === true)
  .map(([name]) => name)
  .sort();

const tsTypeOf = (schema) => {
  if (schema && schema.$ref) return schema.$ref.split('/').pop();
  if (schema && (schema.type === 'integer' || schema.type === 'number')) return 'number';
  if (schema && schema.type === 'boolean') return 'boolean';
  return 'string';
};

const operations = [];
for (const [path, methods] of Object.entries(spec.paths ?? {})) {
  for (const operation of Object.values(methods)) {
    if (!operation || !operation.operationId) continue;
    const params = (operation.parameters ?? []).filter((parameter) => parameter.in === 'path');
    operations.push({ path, operationId: operation.operationId, params });
  }
}
operations.sort((left, right) => left.operationId.localeCompare(right.operationId));

const imports = brands.length
  ? `import type { ${brands.join(', ')} } from './types.gen.js';\n\n`
  : '';
const coercions = brands
  .map((name) => `export const as${name} = (value: string): ${name} => value as ${name};`)
  .join('\n');

const builders = operations
  .map(({ path, operationId, params }) => {
    if (params.length === 0) {
      return `  ${operationId}: () => \`${path}\`,`;
    }
    const template = path.replace(
      /\{([^}]+)\}/g,
      (_, name) => '${encode(params.' + name + ')}',
    );
    const argumentType = params
      .map((parameter) => `${parameter.name}: ${tsTypeOf(parameter.schema)}`)
      .join('; ');
    return `  ${operationId}: (params: { ${argumentType} }) =>\n    \`${template}\`,`;
  })
  .join('\n');

const source = `// Generated from openapi.json by scripts/generate_routes.mjs. Do not edit.
${imports}${coercions}

const encode = (value: string | number | boolean): string => encodeURIComponent(String(value));

/** Typed URL builders, one per operation, keyed by operation id. */
export const routes = {
${builders}
} as const;

export type RouteName = keyof typeof routes;
`;

writeFileSync(outPath, source);
console.error(`generate_routes: wrote ${operations.length} route builders`);
