import { createBrowserRouter, Navigate, Outlet, RouterProvider, useParams } from 'react-router-dom';
import { RequireAuth } from './auth/RequireAuth';
import { Layout } from './components/Layout';
import { EmptyState, PageHeader, Spinner, Stack } from './design-system';
import { EntriesPage } from './pages/EntriesPage';
import { EntryPage } from './pages/EntryPage';
import { ApiKeysPage } from './pages/ApiKeysPage';
import { LoginPage } from './pages/LoginPage';
import { ProjectSettingsPage } from './pages/ProjectSettingsPage';
import { TeamPage } from './pages/TeamPage';
import { useWorkspace, WorkspaceProvider } from './workspace/WorkspaceContext';

/** Sends a user without a project in the URL to their first project. */
function ProjectRedirect() {
  const { projects, loading } = useWorkspace();
  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }
  if (projects.length === 0) {
    return (
      <Stack gap={4}>
        <PageHeader title="No projects" />
        <EmptyState title="Nothing to show" description="Create a project from the switcher." />
      </Stack>
    );
  }
  return <Navigate to={`/projects/${projects[0].id}/entries`} replace />;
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
                  { path: 'settings', element: <ProjectSettingsPage /> },
                ],
              },
              {
                path: 'teams/:team',
                children: [{ index: true, element: <TeamPage /> }],
              },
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
