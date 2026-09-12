import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react';
import {
  createProject as apiCreateProject,
  createTeam as apiCreateTeam,
  getMe,
  type Me,
  type MeProject,
  type MeTeam,
  type Project,
  type Team,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import { useAuth } from '../auth/AuthContext';

type WorkspaceContextValue = {
  me: Me | null;
  loading: boolean;
  error: string | null;
  projects: MeProject[];
  teams: MeTeam[];
  reload: () => Promise<void>;
  project: (projectId: number) => MeProject | null;
  team: (teamId: number) => MeTeam | null;
  createProject: (
    teamId: number,
    slug: string,
    name: string,
    description?: string,
  ) => Promise<Project>;
  createTeam: (slug: string, name: string) => Promise<Team>;
};

const WorkspaceContext = createContext<WorkspaceContextValue | undefined>(undefined);

export function WorkspaceProvider({ children }: { children: ReactNode }) {
  const { status } = useAuth();
  const [me, setMe] = useState<Me | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const reload = useCallback(async () => {
    const result = await getMe({});
    if (result.data) {
      setMe(result.data);
      setError(null);
    } else {
      setError(apiErrorMessage(result.error));
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    if (status === 'authenticated') void reload();
    else if (status === 'anonymous') {
      setMe(null);
      setLoading(false);
    }
  }, [status, reload]);

  const projects = useMemo(() => me?.projects ?? [], [me]);
  const teams = useMemo(() => me?.teams ?? [], [me]);

  const createProject = useCallback(
    async (teamId: number, slug: string, name: string, description?: string) => {
      const result = await apiCreateProject({
        path: { team: teamId },
        body: { slug, name, description: description || null },
      });
      if (!result.data) throw new Error(apiErrorMessage(result.error));
      await reload();
      return result.data;
    },
    [reload],
  );

  const createTeam = useCallback(
    async (slug: string, name: string) => {
      const result = await apiCreateTeam({ body: { slug, name } });
      if (!result.data) throw new Error(apiErrorMessage(result.error));
      await reload();
      return result.data;
    },
    [reload],
  );

  const value = useMemo(
    () => ({
      me,
      loading,
      error,
      projects,
      teams,
      reload,
      project: (projectId: number) => projects.find((item) => item.id === projectId) ?? null,
      team: (teamId: number) => teams.find((item) => item.id === teamId) ?? null,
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
export function useProjectRole(projectId: number): string | null {
  const { project } = useWorkspace();
  return project(projectId)?.role ?? null;
}
