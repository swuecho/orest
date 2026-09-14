import { createBrowserRouter, Navigate, Outlet, RouterProvider, useParams } from 'react-router-dom';
import { RequireAuth } from './auth/RequireAuth';
import { Layout } from './components/Layout';
import { EntriesPage } from './pages/EntriesPage';
import { EntryPage } from './pages/EntryPage';
import { ApiKeysPage } from './pages/ApiKeysPage';
import { HomePage } from './pages/HomePage';
import { LoginPage } from './pages/LoginPage';
import { NewProjectPage } from './pages/NewProjectPage';
import { ProjectSettingsPage } from './pages/ProjectSettingsPage';
import { TeamsPage, NewTeamPage } from './pages/TeamsPage';
import { TeamPage } from './pages/TeamPage';
import { WorkspaceProvider } from './workspace/WorkspaceContext';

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
              { index: true, element: <HomePage /> },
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
                  { path: 'projects/new', element: <NewProjectPage /> },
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
              { path: '*', element: <HomePage /> },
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
