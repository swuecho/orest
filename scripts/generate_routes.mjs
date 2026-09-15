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

const fail = (message) => {
  console.error(`generate_routes: ${message}`);
  process.exit(1);
};

const brands = Object.entries(spec.components?.schemas ?? {})
  .filter(([, schema]) => schema && schema['x-brand'] === true)
  .map(([name]) => name)
  .sort();

const tsTypeOf = (operationId, name, schema) => {
  if (!schema) fail(`${operationId}: path parameter ${name} has no schema`);
  if (schema.$ref) {
    const type = schema.$ref.split('/').pop();
    // A path parameter is a scalar, so a `$ref` must be one of the branded ids the
    // builder imports. Anything else would emit an unimported type name.
    if (!brands.includes(type)) {
      fail(`${operationId}: path parameter ${name} references ${type}, which is not branded`);
    }
    return type;
  }
  if (schema.type === 'integer' || schema.type === 'number') return 'number';
  if (schema.type === 'boolean') return 'boolean';
  return 'string';
};

const validatePlaceholders = (path, operationId, params) => {
  const placeholders = [...path.matchAll(/\{([^}]+)\}/g)].map((match) => match[1]);
  const names = params.map((parameter) => parameter.name);
  const missing = placeholders.filter((name) => !names.includes(name));
  const extra = names.filter((name) => !placeholders.includes(name));
  if (missing.length > 0 || extra.length > 0) {
    fail(
      `${operationId}: ${path} templates [${placeholders}] but declares [${names}] ` +
        `(missing: ${missing.join(', ') || 'none'}; extra: ${extra.join(', ') || 'none'})`,
    );
  }
  if (new Set(names).size !== names.length) {
    fail(`${operationId}: duplicate path parameter in ${path}`);
  }
};

const operations = [];
const operationIds = new Set();
for (const [path, item] of Object.entries(spec.paths ?? {})) {
  if (!item || typeof item !== 'object') continue;
  const inherited = Array.isArray(item.parameters) ? item.parameters : [];
  for (const [method, operation] of Object.entries(item)) {
    if (method === 'parameters') continue;
    if (!operation || typeof operation !== 'object' || !operation.operationId) continue;
    if (operationIds.has(operation.operationId)) {
      fail(`duplicate operationId ${operation.operationId}`);
    }
    operationIds.add(operation.operationId);
    const params = [...inherited, ...(operation.parameters ?? [])].filter(
      (parameter) => parameter.in === 'path',
    );
    validatePlaceholders(path, operation.operationId, params);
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
      .map((parameter) => `${parameter.name}: ${tsTypeOf(operationId, parameter.name, parameter.schema)}`)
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
