import { useEffect, useMemo, useRef, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronDownIcon, ChevronRightIcon, LayersIcon, UsersIcon } from './icons';

/** An accessible, in-place team/project switcher for the application top bar. */
export function ScopeButton({ parent, current }: { parent?: string; current?: string }) {
  const { projects, teams } = useWorkspace();
  const params = useParams();
  const root = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const search = useRef<HTMLInputElement>(null);
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');

  useEffect(() => {
    if (!open) return;
    const onPointerDown = (event: PointerEvent) => {
      if (!root.current?.contains(event.target as Node)) setOpen(false);
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setOpen(false);
        trigger.current?.focus();
      }
    };
    window.addEventListener('pointerdown', onPointerDown);
    window.addEventListener('keydown', onKeyDown);
    search.current?.focus();
    return () => {
      window.removeEventListener('pointerdown', onPointerDown);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [open]);

  const groups = useMemo(() => {
    const normalized = query.trim().toLocaleLowerCase();
    const namedTeams = teams.map((team) => ({
      team,
      projects: projects.filter((project) => project.teamId === team.id && (
        !normalized || project.name.toLocaleLowerCase().includes(normalized) ||
        project.slug.toLocaleLowerCase().includes(normalized) || team.name.toLocaleLowerCase().includes(normalized)
      )),
    })).filter((group) => group.projects.length > 0 || (!normalized && params.team === group.team.id));
    const shared = projects.filter((project) => !teams.some((team) => team.id === project.teamId) && (
      !normalized || project.name.toLocaleLowerCase().includes(normalized) || project.slug.toLocaleLowerCase().includes(normalized)
    ));
    return { namedTeams, shared };
  }, [params.team, projects, query, teams]);

  const close = () => {
    setOpen(false);
    setQuery('');
  };

  return (
    <div className="scope-switcher" ref={root}>
      <button
        type="button"
        ref={trigger}
        className="shell-current"
        title={`${parent ? `${parent} / ` : ''}${current ?? 'Home'} — switch workspace`}
        aria-label={`Switch workspace. Current: ${current ?? 'Home'}${parent ? `, team: ${parent}` : ''}`}
        aria-haspopup="dialog"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        <span className="shell-current__path">
          {parent ? <><span className="shell-current__parent" title={parent}>{parent}</span><ChevronRightIcon size={14} className="shell-current__sep" /></> : null}
          <span className="shell-current__name" title={current}>{current ?? 'Home'}</span>
        </span>
        <span className="shell-current__hint">Switch workspace</span>
        <ChevronDownIcon size={14} className="shell-current__chevron" />
      </button>

      {open ? (
        <div className="scope-switcher__panel" role="dialog" aria-label="Switch team or project">
          <div className="scope-switcher__header"><strong>Switch workspace</strong><span>Choose a project to open</span></div>
          <div className="scope-switcher__search">
            <label htmlFor="workspace-search">Search</label>
            <input id="workspace-search" ref={search} className="ds-input" type="search" value={query} placeholder="Team, project, or key…" onChange={(event) => setQuery(event.target.value)} />
          </div>
          <div className="scope-switcher__results">
            {groups.namedTeams.map(({ team, projects: teamProjects }) => (
              <section className="scope-switcher__group" key={team.id} aria-labelledby={`switch-team-${team.id}`}>
                <Link id={`switch-team-${team.id}`} className="scope-switcher__team" to={`/teams/${team.id}/projects`} onClick={close} title={team.name}><UsersIcon size={14} /><span>{team.name}</span></Link>
                {teamProjects.map((project) => (
                  <Link key={project.id} className={`scope-switcher__project${params.project === project.id ? ' scope-switcher__project--current' : ''}`} to={`/projects/${project.id}/entries`} onClick={close} aria-current={params.project === project.id ? 'page' : undefined} title={`${project.name} (${project.slug})`}>
                    <LayersIcon size={15} /><span><strong>{project.name}</strong><small>{project.slug}</small></span>{params.project === project.id ? <em>Current</em> : null}
                  </Link>
                ))}
              </section>
            ))}
            {groups.shared.length > 0 ? (
              <section className="scope-switcher__group" aria-labelledby="switch-shared">
                <Link id="switch-shared" className="scope-switcher__team" to="/shared-projects" onClick={close}><LayersIcon size={14} /><span>Shared with me</span></Link>
                {groups.shared.map((project) => (
                  <Link key={project.id} className={`scope-switcher__project${params.project === project.id ? ' scope-switcher__project--current' : ''}`} to={`/projects/${project.id}/entries`} onClick={close} title={`${project.name} (${project.slug})`}>
                    <LayersIcon size={15} /><span><strong>{project.name}</strong><small>{project.slug}</small></span>{params.project === project.id ? <em>Current</em> : null}
                  </Link>
                ))}
              </section>
            ) : null}
            {groups.namedTeams.length === 0 && groups.shared.length === 0 ? <p className="scope-switcher__empty">No matching projects.</p> : null}
          </div>
          <Link className="scope-switcher__footer" to="/" onClick={close}>Browse all teams and projects</Link>
        </div>
      ) : null}
    </div>
  );
}
