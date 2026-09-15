import type { MeProject, RegistryEntry, RegistryVersionSummary } from '@api';

/**
 * Closed vocabularies from the API contract.
 *
 * The types are derived from the generated client, so a backend enum change or a typo
 * fails `tsc` here instead of drifting silently. The arrays are the runtime form used
 * by `<select>` options.
 */
export type EntryKind = RegistryEntry['kind'];
export type EntryVisibility = RegistryEntry['visibility'];
export type EntryStatus = RegistryEntry['status'];
export type EntryFormat = RegistryVersionSummary['format'];
export type Role = NonNullable<MeProject['role']>;

export const KINDS: readonly EntryKind[] = ['config', 'template', 'prompt'];
export const FORMATS: readonly EntryFormat[] = ['text', 'json', 'yaml', 'markdown'];
export const STATUSES: readonly EntryStatus[] = ['active', 'archived'];

/** Narrows a URL or form string to a known kind, or `undefined` when it is not one. */
export function asEntryKind(value: string | null | undefined): EntryKind | undefined {
  return KINDS.find((kind) => kind === value);
}

/** Narrows a URL or form string to a known status, or `undefined` when it is not one. */
export function asEntryStatus(value: string | null | undefined): EntryStatus | undefined {
  return STATUSES.find((status) => status === value);
}
