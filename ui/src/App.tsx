import { createBrowserRouter, Navigate, Outlet, RouterProvider, useParams } from 'react-router-dom';
import { RequireAuth } from './auth/RequireAuth';
import { Layout } from './components/Layout';
import { Button, EmptyState, Spinner } from './design-system';
import { EntriesPage } from './pages/EntriesPage';
import { EntryPage } from './pages/EntryPage';
import { ApiKeysPage } from './pages/ApiKeysPage';
import { LoginPage } from './pages/LoginPage';
import { ProjectSettingsPage } from './pages/ProjectSettingsPage';
import { TeamsPage, NewTeamPage } from './pages/TeamsPage';
import { readLastLocation } from './workspace/navigation';
import { TeamPage } from './pages/TeamPage';
import { useWorkspace, WorkspaceProvider } from './workspace/WorkspaceContext';

/** Restore a validated location, with a team or direct-project fallback. */
function ProjectRedirect() {
  const { me, projects, teams, loading, error, reload } = useWorkspace();
  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }
  if (error || !me) return <EmptyState title="Unable to load your teams" description={error ?? 'Please try again.'} action={<Button variant="secondary" onClick={() => void reload()}>Try again</Button>} />;
  const saved = readLastLocation(me.id, { projects, teams });
  // Entries are the everyday surface, so open the first project rather than a
  // team management page when there is no saved location to restore.
  const destination = saved ?? (projects[0] ? `/projects/${projects[0].id}/entries` : teams[0] ? `/teams/${teams[0].id}/projects` : '/teams');
  return <Navigate to={destination} replace />;
}

function TeamIndexRedirect() {
  const { team } = useParams();
  return <Navigate to={`/teams/${team}/projects`} replace />;
}

function ProjectSettingsRedirect() {
  const { project } = useParams();
  return <Navigate to={`/projects/${project}/settings/general`} replace />;
}

function ProjectIndexRedirect() {
  const { project } = useParams();
  return <Navigate to={`/projects/${project}/entries`} replace />;
}

/** Makes the loaded workspace available to every authenticated route. */
function WorkspaceBoundary() {
  return (
    <WorkspaceProvider>
      <Outlet />
    </WorkspaceProvider>
  );
}

/** App chrome shared by every page in the authenticated area. */
function AppLayout() {
  return (
    <Layout>
      <Outlet />
    </Layout>
  );
}

const router = createBrowserRouter([
  { path: '/login', element: <LoginPage /> },
  {
    element: <RequireAuth />,
    children: [
      {
        element: <WorkspaceBoundary />,
        children: [
          {
            path: '/',
            element: <AppLayout />,
            children: [
              { index: true, element: <ProjectRedirect /> },
              {
                path: 'projects/:project',
                children: [
                  { index: true, element: <ProjectIndexRedirect /> },
                  { path: 'entries', element: <EntriesPage /> },
                  { path: 'entries/:id', element: <EntryPage /> },
                  { path: 'settings', element: <ProjectSettingsRedirect /> },
                  { path: 'settings/general', element: <ProjectSettingsPage section="general" /> },
                  { path: 'settings/access', element: <ProjectSettingsPage section="members" /> },
                  { path: 'settings/channels', element: <ProjectSettingsPage section="tags" /> },
                ],
              },
              {
                path: 'teams/:team',
                children: [
                  { index: true, element: <TeamIndexRedirect /> },
                  { path: 'projects', element: <TeamPage section="projects" /> },
                  { path: 'members', element: <TeamPage section="people" /> },
                  { path: 'settings', element: <TeamPage section="settings" /> },
                ],
              },
              { path: 'teams', element: <TeamsPage /> },
              { path: 'teams/new', element: <NewTeamPage /> },
              { path: 'shared-projects', element: <TeamsPage shared /> },
              { path: 'account/api-keys', element: <ApiKeysPage /> },
              {
                path: 'settings/api-keys',
                element: <Navigate to="/account/api-keys" replace />,
              },
              { path: '*', element: <ProjectRedirect /> },
            ],
          },
        ],
      },
    ],
  },
]);

export function App() {
  return <RouterProvider router={router} />;
}
