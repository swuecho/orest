import type { MeProject, MeTeam } from '@api';

type NavigationAccess = { projects: Pick<MeProject, 'id'>[]; teams: Pick<MeTeam, 'id'>[] };

export function isAccessibleLocation(path: string, { projects, teams }: NavigationAccess): boolean {
  const pathname = path.split('?')[0];
  const project = pathname.match(/^\/projects\/([^/]+)\/(entries(?:\/[^/]+)?|settings(?:\/(general|access|channels))?)$/);
  if (project) return projects.some((item) => item.id === project[1]);
  const team = pathname.match(/^\/teams\/([^/]+)\/(projects|members|settings)$/);
  if (team) return teams.some((item) => item.id === team[1]);
  return pathname === '/shared-projects' || pathname === '/teams';
}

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
