import { Link, NavLink, useLocation, useParams } from 'react-router-dom';
import { Badge, cx } from '../design-system';
import { canEdit } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { Breadcrumbs } from './Breadcrumbs';
import { ChevronLeftIcon, LayersIcon, SettingsIcon, UsersIcon } from './icons';
import { ProjectSwitcher } from './ProjectSwitcher';
import { UserMenu } from './UserMenu';

export function Layout({ children }: { children: React.ReactNode }) {
  const { project, team } = useWorkspace();
  const location = useLocation();
  const params = useParams();
  const isAccount = location.pathname.startsWith('/account');
  const projectId = params.project ?? null;
  const current = projectId !== null ? project(projectId) : null;
  const currentTeam = current ? team(current.teamId) : null;
  const role = current?.role ?? null;
  const navClass = ({ isActive }: { isActive: boolean }) =>
    cx('app-nav__link', isActive && 'app-nav__link--active');

  return (
    <div className="app-shell">
      <header className="app-topbar">
        <Link to="/" className="app-brand">
          <span className="app-brand__mark">
            <LayersIcon size={16} />
          </span>
          <span className="app-brand__name">Registry</span>
        </Link>
        {isAccount ? (
          <Link to="/" className="app-back" title="Back to the registry">
            <ChevronLeftIcon size={16} />
            Back to registry
          </Link>
        ) : (
          <ProjectSwitcher />
        )}
        <nav className="app-nav">
          {current ? (
            <>
              <NavLink to={`/projects/${current.id}/entries`} className={navClass}>
                Entries
              </NavLink>
              <NavLink to={`/projects/${current.id}/settings`} className={navClass}>
                <SettingsIcon size={15} />
                Settings
              </NavLink>
              {currentTeam ? (
                <>
                  <span className="app-nav__divider" aria-hidden />
                  <NavLink
                    to={`/teams/${current.teamId}`}
                    className={({ isActive }) =>
                      cx('app-nav__link', 'app-nav__link--team', isActive && 'app-nav__link--active')
                    }
                    title={`Team · ${currentTeam.name}`}
                  >
                    <UsersIcon size={15} />
                    <span className="app-nav__team-name">{currentTeam.name}</span>
                  </NavLink>
                </>
              ) : null}
            </>
          ) : null}
        </nav>
        <div className="app-session">
          {current && !canEdit(role) ? <Badge tone="neutral">View only</Badge> : null}
          <UserMenu />
        </div>
      </header>
      <main className="app-content">
        <Breadcrumbs />
        {children}
      </main>
    </div>
  );
}
