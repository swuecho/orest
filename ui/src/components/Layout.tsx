import { Link, NavLink, useNavigate, useParams } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext';
import { Badge, Button, cx } from '../design-system';
import { canEdit } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { Breadcrumbs } from './Breadcrumbs';
import { LayersIcon, LogOutIcon, SettingsIcon, UsersIcon } from './icons';
import { ProjectSwitcher } from './ProjectSwitcher';

export function Layout({ children }: { children: React.ReactNode }) {
  const { user, logout } = useAuth();
  const { project, team } = useWorkspace();
  const navigate = useNavigate();
  const params = useParams();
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
        <ProjectSwitcher />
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
          {user ? (
            <>
              <span className="app-user" title={user.email}>
                <span className="app-avatar">{user.username.slice(0, 1)}</span>
                <span className="app-user__name">{user.username}</span>
              </span>
              <Button
                variant="ghost"
                size="sm"
                onClick={() => {
                  logout();
                  navigate('/login', { replace: true });
                }}
              >
                <LogOutIcon size={15} />
                Log out
              </Button>
            </>
          ) : null}
        </div>
      </header>
      <main className="app-content">
        <Breadcrumbs />
        {children}
      </main>
    </div>
  );
}
