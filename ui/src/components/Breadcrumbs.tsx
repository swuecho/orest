import { Fragment } from 'react';
import { Link, useLocation, useParams } from 'react-router-dom';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronRightIcon } from './icons';

export function Breadcrumbs({ entryName }: { entryName?: string }) {
  const { pathname } = useLocation();
  const params = useParams();
  const { project: findProject, team: findTeam } = useWorkspace();
  const project = params.project ? findProject(params.project) : null;
  const team = findTeam(project?.teamId ?? params.team ?? '');
  const crumbs: { label: string; to?: string }[] = [];
  if (pathname.startsWith('/account')) crumbs.push({ label: 'Account' }, { label: 'Personal API keys' });
  else if (params.project) {
    crumbs.push(team ? { label: team.name, to: `/teams/${team.id}/projects` } : { label: 'Shared with me', to: '/shared-projects' });
    crumbs.push({ label: project?.name ?? 'Project', to: `/projects/${params.project}/entries` });
    if (pathname.includes('/settings')) {
      crumbs.push({ label: 'Settings', to: `/projects/${params.project}/settings/general` });
      crumbs.push({ label: pathname.endsWith('/access') ? 'Access' : pathname.endsWith('/channels') ? 'Release channels' : 'General' });
    } else {
      crumbs.push({ label: 'Entries', to: `/projects/${params.project}/entries` });
      if (params.id) crumbs.push({ label: entryName ?? `Entry ${params.id}` });
    }
  } else if (team) {
    crumbs.push({ label: team.name, to: `/teams/${team.id}/projects` });
    if (pathname.endsWith('/projects/new')) {
      crumbs.push({ label: 'Projects', to: `/teams/${team.id}/projects` });
      crumbs.push({ label: 'New project' });
    } else {
      crumbs.push({ label: pathname.endsWith('/members') ? 'Members' : pathname.endsWith('/settings') ? 'Team settings' : 'Projects' });
    }
  } else if (pathname === '/shared-projects') crumbs.push({ label: 'Shared with me' });
  else {
    crumbs.push({ label: 'All teams', to: '/teams' });
    if (pathname === '/teams/new') crumbs.push({ label: 'New team' });
  }
  return <nav className="app-breadcrumbs" aria-label="Breadcrumb" title={crumbs.map((crumb) => crumb.label).join(' / ')}>
    {crumbs.map((crumb, index) => <Fragment key={index}>
      {index > 0 ? <ChevronRightIcon size={14} className="app-breadcrumbs__sep" /> : null}
      {index === crumbs.length - 1 ? <span aria-current="page" className="app-breadcrumbs__current">{crumb.label}</span>
        : crumb.to ? <Link className="app-breadcrumbs__link" to={crumb.to}>{crumb.label}</Link> : <span>{crumb.label}</span>}
    </Fragment>)}
  </nav>;
}
