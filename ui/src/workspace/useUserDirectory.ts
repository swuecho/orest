import { useCallback, useMemo } from 'react';
import { useQuery, type UseQueryResult } from '@tanstack/react-query';
import type { ErrorMessage, Me, UserSummary } from '@api';
import type { ProjectId, TeamId } from '../api/ids';
import { listProjectUsersOptions, listTeamUsersOptions } from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { useWorkspace } from './WorkspaceContext';

export type UserDirectory = {
  /** Display name for a user id, falling back to `#id`. */
  name: (userId: string | null | undefined) => string;
  /** Avatar image URL, when the server has one. */
  image: (userId: string | null | undefined) => string | undefined;
  /** People visible in this scope, for searchable member selection. */
  users: UserSummary[];
  /** Resolves an exact email, username, or valid numeric id to its user id. */
  resolve: (value: string) => string | undefined;
  loading: boolean;
  error: string | null;
};

/**
 * Resolves the user ids that appear in a project or team (members, owners,
 * watchers, authors, activity actors) to display names. The current user is
 * resolved from the session so they always have a name.
 *
 * Both callers below run a generated `queryOptions` from the contract, so
 * caching, deduplication, and refetching are handled by the shared query client
 * instead of a hand-written `useEffect`.
 */
function useDirectory(
  query: UseQueryResult<{ users: UserSummary[] }, ErrorMessage>,
  me: Me | null,
): UserDirectory {
  const users = useMemo(() => {
    const map = new Map<string, UserSummary>();
    for (const user of query.data?.users ?? []) map.set(user.id, user);
    return map;
  }, [query.data]);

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

  const resolve = useCallback(
    (value: string) => {
      const trimmed = value.trim();
      const normalized = trimmed.toLocaleLowerCase();
      if (!normalized) return undefined;
      if (/^[1-9][0-9]*$/.test(trimmed)) return trimmed;
      return [...users.values()].find(
        (user) =>
          user.username.toLocaleLowerCase() === normalized ||
          user.email.toLocaleLowerCase() === normalized,
      )?.id;
    },
    [users],
  );

  return {
    name,
    image,
    users: [...users.values()].sort((a, b) => a.username.localeCompare(b.username)),
    resolve,
    loading: query.isPending,
    error: query.error ? apiErrorMessage(query.error) : null,
  };
}

export function useProjectUserDirectory(projectId: ProjectId): UserDirectory {
  const { me } = useWorkspace();
  return useDirectory(useQuery(listProjectUsersOptions({ path: { project: projectId } })), me);
}

export function useTeamUserDirectory(teamId: TeamId): UserDirectory {
  const { me } = useWorkspace();
  return useDirectory(useQuery(listTeamUsersOptions({ path: { team: teamId } })), me);
}
