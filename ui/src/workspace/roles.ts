import type { Role } from '../api/vocab';

export type { Role };

const RANK: Record<Role, number> = { viewer: 0, member: 1, admin: 2, owner: 3 };

/** -1 for "not a member" so `atLeast` fails for every threshold. */
export function rank(role: Role | null | undefined): number {
  if (!role) return -1;
  return RANK[role] ?? -1;
}

export function atLeast(role: Role | null | undefined, minimum: Role): boolean {
  return rank(role) >= RANK[minimum];
}

export const canView = (role: Role | null | undefined) => atLeast(role, 'viewer');
export const canEdit = (role: Role | null | undefined) => atLeast(role, 'member');
export const canMoveProtectedTag = (role: Role | null | undefined) =>
  atLeast(role, 'admin');
export const canDeleteEntry = (role: Role | null | undefined) => atLeast(role, 'admin');
export const canManageMembers = (role: Role | null | undefined) => atLeast(role, 'admin');
export const canManageTags = (role: Role | null | undefined) => atLeast(role, 'admin');
export const canManageProject = (role: Role | null | undefined) => atLeast(role, 'admin');
export const canManageTeam = (role: Role | null | undefined) => atLeast(role, 'admin');
export const canDeleteTeam = (role: Role | null | undefined) => atLeast(role, 'owner');

export const ROLE_LABELS: Record<Role, string> = {
  owner: 'Owner',
  admin: 'Admin',
  member: 'Editor',
  viewer: 'Viewer',
};

export const ASSIGNABLE_ROLES: readonly Role[] = ['viewer', 'member', 'admin', 'owner'];

export function roleLabel(role: Role | null | undefined): string {
  if (!role) return 'None';
  return ROLE_LABELS[role];
}
