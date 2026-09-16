import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  type ReactNode,
} from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  type Me,
  type MeProject,
  type MeTeam,
  type Project,
  type Team,
} from '@api';
import type { TeamId } from '../api/ids';
import {
  createProjectMutation,
  createTeamMutation,
  getMeOptions,
  getMeQueryKey,
} from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { useAuth } from '../auth/AuthContext';

type WorkspaceContextValue = {
  me: Me | null;
  loading: boolean;
  error: string | null;
  projects: MeProject[];
  teams: MeTeam[];
  reload: () => Promise<void>;
  project: (projectId: string) => MeProject | null;
  team: (teamId: string) => MeTeam | null;
  createProject: (
    teamId: TeamId,
    slug: string,
    name: string,
    description?: string,
  ) => Promise<Project>;
  createTeam: (slug: string, name: string) => Promise<Team>;
};

const WorkspaceContext = createContext<WorkspaceContextValue | undefined>(undefined);

export function WorkspaceProvider({ children }: { children: ReactNode }) {
  const { status } = useAuth();
  const queryClient = useQueryClient();

  // The workspace is a query from the contract, so it is cached and shared, and a
  // refresh invalidates one key instead of threading a manual loading state.
  const meQuery = useQuery({
    ...getMeOptions(),
    enabled: status === 'authenticated',
  });

  const reload = useCallback(async () => {
    await queryClient.invalidateQueries({ queryKey: getMeQueryKey() });
  }, [queryClient]);

  const me = meQuery.data ?? null;
  const loading = status === 'authenticated' && meQuery.isPending;
  const error = meQuery.error ? apiErrorMessage(meQuery.error) : null;

  const projects = useMemo(() => me?.projects ?? [], [me]);
  const teams = useMemo(() => me?.teams ?? [], [me]);

  const createProjectMutationResult = useMutation(createProjectMutation());
  const createTeamMutationResult = useMutation(createTeamMutation());

  const createProject = useCallback(
    async (teamId: TeamId, slug: string, name: string, description?: string) => {
      const data = await createProjectMutationResult.mutateAsync({
        path: { team: teamId },
        body: { slug, name, description: description || null },
      });
      await reload();
      return data;
    },
    [createProjectMutationResult, reload],
  );

  const createTeam = useCallback(
    async (slug: string, name: string) => {
      const data = await createTeamMutationResult.mutateAsync({ body: { slug, name } });
      await reload();
      return data;
    },
    [createTeamMutationResult, reload],
  );

  const value = useMemo(
    () => ({
      me,
      loading,
      error,
      projects,
      teams,
      reload,
      project: (projectId: string) => projects.find((item) => item.id === projectId) ?? null,
      team: (teamId: string) => teams.find((item) => item.id === teamId) ?? null,
      createProject,
      createTeam,
    }),
    [me, loading, error, projects, teams, reload, createProject, createTeam],
  );

  return <WorkspaceContext.Provider value={value}>{children}</WorkspaceContext.Provider>;
}

export function useWorkspace(): WorkspaceContextValue {
  const context = useContext(WorkspaceContext);
  if (!context) throw new Error('useWorkspace must be used inside WorkspaceProvider');
  return context;
}

/** The current user's role on a project, or `null` when they are not a member. */
export function useProjectRole(projectId: string): string | null {
  const { project } = useWorkspace();
  return project(projectId)?.role ?? null;
}
