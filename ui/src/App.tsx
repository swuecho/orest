import { Navigate, Outlet, Route, Routes, useParams } from 'react-router-dom';
import { RequireAuth } from './auth/RequireAuth';
import { Layout } from './components/Layout';
import { EmptyState, PageHeader, Spinner, Stack } from './design-system';
import { EntriesPage } from './pages/EntriesPage';
import { EntryPage } from './pages/EntryPage';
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

export function App() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route
        path="/*"
        element={
          <RequireAuth>
            <WorkspaceProvider>
              <Routes>
                <Route path="/" element={<Layout><Outlet /></Layout>}>
                  <Route index element={<ProjectRedirect />} />
                </Route>
                <Route path="/projects/:project" element={<Layout><Outlet /></Layout>}>
                  <Route index element={<ProjectIndexRedirect />} />
                  <Route path="entries" element={<EntriesPage />} />
                  <Route path="entries/:id" element={<EntryPage />} />
                  <Route path="settings" element={<ProjectSettingsPage />} />
                </Route>
                <Route path="/teams/:team" element={<Layout><Outlet /></Layout>}>
                  <Route index element={<TeamPage />} />
                </Route>
                <Route path="*" element={<ProjectRedirect />} />
              </Routes>
            </WorkspaceProvider>
          </RequireAuth>
        }
      />
    </Routes>
  );
}
