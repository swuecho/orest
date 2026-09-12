export type Role = 'owner' | 'admin' | 'member' | 'viewer';

const RANK: Record<Role, number> = { viewer: 0, member: 1, admin: 2, owner: 3 };

/** -1 for "not a member" so `atLeast` fails for every threshold. */
export function rank(role: string | null | undefined): number {
  if (!role) return -1;
  return RANK[role as Role] ?? -1;
}

export function atLeast(role: string | null | undefined, minimum: Role): boolean {
  return rank(role) >= RANK[minimum];
}

export const canView = (role: string | null | undefined) => atLeast(role, 'viewer');
export const canEdit = (role: string | null | undefined) => atLeast(role, 'member');
export const canMoveProtectedTag = (role: string | null | undefined) => atLeast(role, 'admin');
export const canDeleteEntry = (role: string | null | undefined) => atLeast(role, 'admin');
export const canManageMembers = (role: string | null | undefined) => atLeast(role, 'admin');
export const canManageTags = (role: string | null | undefined) => atLeast(role, 'admin');
export const canManageProject = (role: string | null | undefined) => atLeast(role, 'admin');
export const canManageTeam = (role: string | null | undefined) => atLeast(role, 'admin');
export const canDeleteTeam = (role: string | null | undefined) => atLeast(role, 'owner');

export const ROLE_LABELS: Record<Role, string> = {
  owner: 'Owner',
  admin: 'Admin',
  member: 'Editor',
  viewer: 'Viewer',
};

export const ASSIGNABLE_ROLES: Role[] = ['viewer', 'member', 'admin', 'owner'];

export function roleLabel(role: string | null | undefined): string {
  if (!role) return 'None';
  return ROLE_LABELS[role as Role] ?? role;
}
