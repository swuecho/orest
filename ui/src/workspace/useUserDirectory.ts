import { useCallback, useEffect, useState } from 'react';
import { listProjectUsers, listTeamUsers, type UserSummary } from '@api';
import { apiErrorMessage } from '../api/errors';
import { useWorkspace } from './WorkspaceContext';

export type UserDirectory = {
  /** Display name for a user id, falling back to `#id`. */
  name: (userId: string | null | undefined) => string;
  /** Avatar image URL, when the server has one. */
  image: (userId: string | null | undefined) => string | undefined;
  /** People visible in this scope, for searchable member selection. */
  users: UserSummary[];
  /** Resolves an exact username or a valid numeric id to its user id. */
  resolve: (value: string) => string | undefined;
  loading: boolean;
  error: string | null;
};

/**
 * Resolves the user ids that appear in a project or team (members, owners,
 * watchers, authors, activity actors) to display names. The current user is
 * resolved from the session so they always have a name.
 */
function useDirectory(scope: 'project' | 'team', id: string): UserDirectory {
  const { me } = useWorkspace();
  const [users, setUsers] = useState<Map<string, UserSummary>>(() => new Map());
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);
    void (async () => {
      const result =
        scope === 'project'
          ? await listProjectUsers({ path: { project: id } })
          : await listTeamUsers({ path: { team: id } });
      if (cancelled) return;
      if (result.data) {
        const map = new Map<string, UserSummary>();
        for (const user of result.data.users) map.set(user.id, user);
        setUsers(map);
      } else {
        setError(apiErrorMessage(result.error));
      }
      setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [scope, id]);

  const name = useCallback(
    (userId: string | null | undefined) => {
      if (userId == null) return '';
      if (me && me.id === userId) return me.username;
      return users.get(userId)?.username ?? `#${userId}`;
    },
    [users, me],
  );

  const image = useCallback(
    (userId: string | null | undefined) => {
      if (userId == null) return undefined;
      return users.get(userId)?.image ?? undefined;
    },
    [users],
  );

  const resolve = useCallback((value: string) => {
    const normalized = value.trim().toLocaleLowerCase();
    if (!normalized) return undefined;
    if (/^[1-9][0-9]*$/.test(value.trim())) return value.trim();
    return [...users.values()].find((user) => user.username.toLocaleLowerCase() === normalized)?.id;
  }, [users]);

  return { name, image, users: [...users.values()].sort((a, b) => a.username.localeCompare(b.username)), resolve, loading, error };
}

export function useProjectUserDirectory(projectId: string): UserDirectory {
  return useDirectory('project', projectId);
}

export function useTeamUserDirectory(teamId: string): UserDirectory {
  return useDirectory('team', teamId);
}
