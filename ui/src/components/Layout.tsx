import { createContext, useContext, useEffect, useRef, useState } from 'react';
import { Link, NavLink, useLocation, useParams } from 'react-router-dom';
import { Badge, Button, cx } from '../design-system';
import { canEdit, roleLabel, type Role } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { isAccessibleLocation, rememberLocation, writeSelection } from '../workspace/navigation';
import { Breadcrumbs } from './Breadcrumbs';
import { HomeIcon, KeyIcon, LayersIcon, SettingsIcon, UsersIcon } from './icons';
import { ScopeButton } from './ScopeButton';
import { UserMenu } from './UserMenu';

const EntryContext = createContext<(value: { id: string; name: string } | null) => void>(() => {});
export function useEntryBreadcrumb(id: string, name?: string) {
  const setEntry = useContext(EntryContext);
  useEffect(() => {
    setEntry(name ? { id, name } : null);
    return () => setEntry(null);
  }, [id, name, setEntry]);
}

const navClass = ({ isActive }: { isActive: boolean }) =>
  cx('app-nav__link', isActive && 'app-nav__link--active');

/** Shows the level the user is currently on so the sidebar never mixes scopes. */
function ScopeHeading({
  label,
  name,
  role,
}: {
  label: string;
  name: string;
  role?: Role | null;
}) {
  return (
    <div className="shell-scope-head">
      <p className="shell-scope-head__label">{label}</p>
      <div className="shell-scope-head__row">
        <strong className="shell-scope-head__name" title={name}>
          {name}
        </strong>
        {role ? <Badge tone="neutral">{roleLabel(role)}</Badge> : null}
      </div>
    </div>
  );
}

/** A project always sits inside a team; this links back up that hierarchy. */
function ParentLink({ to, label, name }: { to: string; label: string; name: string }) {
  return (
    <Link className="shell-parent" to={to} title={`${label}: ${name}`}>
      <span className="shell-parent__label">{label}</span>
      <span className="shell-parent__name">{name}</span>
    </Link>
  );
}

function DirectoryLinks() {
  return (
    <div className="shell-sidebar-footer">
      <NavLink to="/teams" end className={navClass}>
        All teams
      </NavLink>
      <NavLink to="/shared-projects" className={navClass}>
        Shared with me
      </NavLink>
    </div>
  );
}

export function Layout({ children }: { children: React.ReactNode }) {
  const workspace = useWorkspace();
  const { project, team, me, loading } = workspace;
  const location = useLocation();
  const params = useParams();
  const current = params.project ? project(params.project) : null;
  const currentTeam = current ? team(current.teamId) : params.team ? team(params.team) : null;
  const isAccount = location.pathname.startsWith('/account');
  const isShared = location.pathname === '/shared-projects' || Boolean(current && !currentTeam);
  const [entry, setEntry] = useState<{ id: string; name: string } | null>(null);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const drawer = useRef<HTMLDialogElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const closeDrawer = () => {
    if (drawer.current?.open) drawer.current.close();
  };

  useEffect(() => {
    if (me && !loading) {
      // Remember the working project so Home can offer it for the next visit.
      if (current) {
        writeSelection(me.id, { teamId: currentTeam?.id ?? null, projectId: current.id });
      }
      if (isAccessibleLocation(location.pathname + location.search, workspace)) {
        rememberLocation(me.id, location.pathname + location.search);
      }
    }
    closeDrawer();
  }, [location.pathname, location.search, me, loading, current, currentTeam]);

  useEffect(() => {
    const media = window.matchMedia('(min-width: 801px)');
    const close = () => {
      if (media.matches) closeDrawer();
    };
    media.addEventListener('change', close);
    return () => media.removeEventListener('change', close);
  }, []);

  /** Contextual navigation for exactly one level: directory, team, or project. */
  function scopeSection() {
    if (isAccount) {
      return (
        <nav aria-label="Account navigation" className="shell-nav">
          <ScopeHeading label="Account" name={me?.username ?? 'Personal'} />
          <NavLink to="/account/api-keys" className={navClass}>
            <KeyIcon size={16} />
            Personal API keys
          </NavLink>
        </nav>
      );
    }

    if (current) {
      return (
        <>
          <ScopeHeading label="Project" name={current.name} role={current.role} />
          <nav aria-label="Project navigation" className="shell-nav">
            <NavLink to={`/projects/${current.id}/entries`} className={navClass}>
              <LayersIcon size={16} />
              Entries
            </NavLink>
            <NavLink to={`/projects/${current.id}/settings`} className={navClass}>
              <SettingsIcon size={16} />
              Project settings
            </NavLink>
          </nav>
          {currentTeam ? (
            <ParentLink
              to={`/teams/${currentTeam.id}/projects`}
              label="Team"
              name={currentTeam.name}
            />
          ) : (
            <ParentLink to="/shared-projects" label="Scope" name="Shared with me" />
          )}
        </>
      );
    }

    if (currentTeam) {
      return (
        <>
          <ScopeHeading label="Team" name={currentTeam.name} role={currentTeam.role} />
          <nav aria-label="Team navigation" className="shell-nav">
            <NavLink to={`/teams/${currentTeam.id}/projects`} className={navClass}>
              <LayersIcon size={16} />
              Projects
            </NavLink>
            <NavLink to={`/teams/${currentTeam.id}/members`} className={navClass}>
              <UsersIcon size={16} />
              Members
            </NavLink>
            <NavLink to={`/teams/${currentTeam.id}/settings`} className={navClass}>
              <SettingsIcon size={16} />
              Team settings
            </NavLink>
          </nav>
          <DirectoryLinks />
        </>
      );
    }

    return (
      <>
        <ScopeHeading
          label={isShared ? 'Scope' : 'Registry'}
          name={isShared ? 'Shared with me' : 'All teams'}
        />
        <nav aria-label="Registry navigation" className="shell-nav">
          <NavLink to="/teams" end className={navClass}>
            <UsersIcon size={16} />
            All teams
          </NavLink>
          <NavLink to="/shared-projects" className={navClass}>
            <LayersIcon size={16} />
            Shared with me
          </NavLink>
        </nav>
      </>
    );
  }

  return (
    <EntryContext.Provider value={setEntry}>
      <div className="app-shell registry-shell">
        <a className="shell-skip" href="#main-content">
          Skip to content
        </a>
        <header className={cx("app-topbar", (isAccount || current || currentTeam || isShared) && "app-topbar--context")}>
          <button
            className="shell-menu-button"
            ref={trigger}
            aria-label="Open navigation"
            aria-haspopup="dialog"
            onClick={() => {
              setDrawerOpen(true);
              drawer.current?.showModal();
            }}
          >
            ☰
          </button>
          <Link to="/" className="app-brand" aria-label="Registry home">
            <span className="app-brand__mark">
              <LayersIcon size={16} />
            </span>
            <span className="app-brand__name">Registry</span>
          </Link>
          {isAccount ? (
            <span className="shell-topbar-context">Personal account</span>
          ) : current || currentTeam || isShared ? (
            <ScopeButton
              parent={current ? currentTeam?.name ?? 'Shared with me' : undefined}
              current={current?.name ?? currentTeam?.name ?? 'Shared with me'}
            />
          ) : null}
          <div className="app-session">
            {current && !canEdit(current.role) ? <Badge tone="neutral">View only</Badge> : null}
            <UserMenu />
          </div>
        </header>
        <div className="shell-body">
          <aside className="shell-sidebar" aria-label="Main navigation">
            <Link to="/" className="app-brand shell-sidebar-brand" aria-label="Registry home">
              <span className="app-brand__mark"><LayersIcon size={20} /></span>
              <span className="app-brand__name">Registry</span>
            </Link>
            <div className="shell-home">
              <NavLink to="/" end className={navClass}>
                <HomeIcon size={16} />
                Home
              </NavLink>
            </div>
            {scopeSection()}
            <div className="shell-sidebar-account"><UserMenu /></div>
          </aside>
          <dialog
            className="shell-drawer"
            ref={drawer}
            aria-label="Navigation"
            onClose={() => {
              setDrawerOpen(false);
              trigger.current?.focus();
            }}
            onClick={(event) => {
              if (event.target === event.currentTarget) closeDrawer();
            }}
          >
            {drawerOpen ? (
              <div className="shell-drawer-content">
                <div className="shell-drawer-heading">
                  <div className="shell-drawer-title">
                    <span className="app-brand__mark"><LayersIcon size={16} /></span>
                    <span><strong>Registry</strong><small>{current ? `${currentTeam?.name ?? 'Shared'} / ${current.name}` : currentTeam?.name ?? 'Workspace navigation'}</small></span>
                  </div>
                  <Button variant="ghost" onClick={closeDrawer} autoFocus>
                    Close
                  </Button>
                </div>
                <div className="shell-home">
                  <NavLink to="/" end className={navClass} onClick={closeDrawer}>
                    <HomeIcon size={16} />
                    Home
                  </NavLink>
                </div>
                {scopeSection()}
              </div>
            ) : null}
          </dialog>
          <main className="app-content" id="main-content" tabIndex={-1}>
            <Breadcrumbs entryName={entry && entry.id === params.id ? entry.name : undefined} />
            {isAccount ? (
              <Link to="/" className="shell-return">
                ← Back to registry
              </Link>
            ) : null}
            {children}
          </main>
        </div>
      </div>
    </EntryContext.Provider>
  );
}
