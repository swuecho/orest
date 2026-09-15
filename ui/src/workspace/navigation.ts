import type { MeProject, MeTeam } from '@api';
import { z } from 'zod';

type NavigationAccess = { projects: Pick<MeProject, 'id'>[]; teams: Pick<MeTeam, 'id'>[] };
type SelectionAccess = { projects: Pick<MeProject, 'id' | 'teamId'>[]; teams: Pick<MeTeam, 'id'>[] };

export function isAccessibleLocation(path: string, { projects, teams }: NavigationAccess): boolean {
  const pathname = path.split('?')[0];
  const project = pathname.match(/^\/projects\/([^/]+)\/(entries(?:\/[^/]+)?|settings(?:\/(general|access|channels))?)$/);
  if (project) return projects.some((item) => item.id === project[1]);
  const team = pathname.match(/^\/teams\/([^/]+)\/(projects|members|settings)$/);
  if (team) return teams.some((item) => item.id === team[1]);
  return pathname === '/shared-projects' || pathname === '/teams';
}

/* --------------------------------------------------- last location (tab) */

export const locationKey = (userId: string) => `registry:last-location:${userId}`;

export function readLastLocation(userId: string, access: NavigationAccess): string | null {
  // Prefer this tab's history so activity in another tab cannot change Back to registry.
  for (const storageName of ['sessionStorage', 'localStorage'] as const) {
    try {
      const storage = globalThis[storageName];
      const saved = storage.getItem(locationKey(userId));
      if (saved && isAccessibleLocation(saved, access)) return saved;
      storage.removeItem(locationKey(userId));
    } catch { /* Navigation remains available when browser storage is disabled. */ }
  }
  return null;
}

export function rememberLocation(userId: string, path: string) {
  for (const storageName of ['sessionStorage', 'localStorage'] as const) {
    try { globalThis[storageName].setItem(locationKey(userId), path); } catch { /* Optional preference. */ }
  }
}

/* ------------------------------------------------ chosen team + project */

/** The team/project the user chose on Home. `teamId` is `null` for Shared with me. */
export type ScopeSelection = { teamId: string | null; projectId: string };

export const selectionKey = (userId: string) => `registry:selection:${userId}`;

// The stored shape, validated on read. `teamId` may be absent in data written by an
// older build, so it is normalized to `null` rather than rejected.
const scopeSelectionSchema = z.object({
  teamId: z
    .string()
    .nullish()
    .transform((value) => value ?? null),
  projectId: z.string().min(1),
});

/** Reads the persisted selection without validating it against `/me`. */
export function readSelection(userId: string): ScopeSelection | null {
  try {
    const raw = globalThis.localStorage.getItem(selectionKey(userId));
    if (!raw) return null;
    // Storage is a trust boundary: the value was written by an older build and can be
    // edited by hand, so it is validated rather than cast.
    const parsed = scopeSelectionSchema.safeParse(JSON.parse(raw));
    return parsed.success ? parsed.data : null;
  } catch {
    return null;
  }
}

/** Persists the chosen scope for a user across sessions. */
export function writeSelection(userId: string, selection: ScopeSelection) {
  try {
    globalThis.localStorage.setItem(selectionKey(userId), JSON.stringify(selection));
  } catch { /* Optional preference. */ }
}

/**
 * Validates a stored selection against the current `/me` payload and derives the
 * owning team from the project, so a stale team id cannot outlive access.
 */
export function resolveSelection(
  userId: string,
  { projects, teams }: SelectionAccess,
): ScopeSelection | null {
  const saved = readSelection(userId);
  if (!saved) return null;
  const project = projects.find((item) => item.id === saved.projectId);
  if (!project) return null;
  return {
    teamId: teams.some((team) => team.id === project.teamId) ? project.teamId : null,
    projectId: project.id,
  };
}
