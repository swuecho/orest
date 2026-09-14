import { Link, useLocation, useParams } from 'react-router-dom';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronRightIcon } from './icons';

/**
 * A single, global hierarchy bar under the topbar.
 *
 * It makes the two levels of the workspace explicit: a project always sits
 * inside a team, while a team can exist on its own (the `/teams/:team` route).
 * Rendering it once in the layout keeps every page consistent instead of each
 * page inventing its own context.
 */
export function Breadcrumbs() {
  const location = useLocation();
  const params = useParams();
  const { project: findProject, team: findTeam } = useWorkspace();
  const project = params.project ? findProject(params.project) : null;
  const teamId = project?.teamId ?? params.team ?? null;
  const team = teamId ? findTeam(teamId) : null;

  // Account-level routes are outside any team or project.
  if (location.pathname.startsWith('/account')) {
    return (
      <nav className="app-breadcrumbs" aria-label="Breadcrumb">
        <span className="app-breadcrumbs__current">Account</span>
        <ChevronRightIcon size={14} className="app-breadcrumbs__sep" />
        <span className="app-breadcrumbs__current">API keys</span>
      </nav>
    );
  }

  if (!team && !project) return null;

  return (
    <nav className="app-breadcrumbs" aria-label="Breadcrumb">
      {team ? (
        project ? (
          <Link className="app-breadcrumbs__link" to={`/teams/${team.id}`}>
            {team.name}
          </Link>
        ) : (
          <span className="app-breadcrumbs__current">{team.name}</span>
        )
      ) : null}
      {project ? (
        <>
          <ChevronRightIcon size={14} className="app-breadcrumbs__sep" />
          <span className="app-breadcrumbs__current">{project.name}</span>
        </>
      ) : null}
      <span className="app-breadcrumbs__scope">{project ? 'Project' : 'Team'}</span>
    </nav>
  );
}
