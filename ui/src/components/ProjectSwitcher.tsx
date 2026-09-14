import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import type { MeProject, MeTeam } from '@api';
import { apiErrorMessage } from '../api/errors';
import { Alert, Badge, Button, Cluster, SelectField, TextField } from '../design-system';
import { atLeast, roleLabel } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronDownIcon, PlusIcon, UsersIcon } from './icons';

type Mode = 'list' | 'project' | 'team';

type TeamGroup = { team: MeTeam | null; projects: MeProject[] };

export function ProjectSwitcher() {
  const { projects, teams, createProject, createTeam } = useWorkspace();
  const navigate = useNavigate();
  const params = useParams();
  const currentId = params.project ?? null;
  const current = currentId !== null ? projects.find((item) => item.id === currentId) ?? null : null;
  const teamParam = params.team ?? null;
  const currentTeam =
    teamParam !== null ? teams.find((item) => item.id === teamParam) ?? null : null;
  const activeTeamId = current?.teamId ?? currentTeam?.id ?? null;

  const [open, setOpen] = useState(false);
  const [mode, setMode] = useState<Mode>('list');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [teamId, setTeamId] = useState('');
  const [slug, setSlug] = useState('');
  const [name, setName] = useState('');
  const ref = useRef<HTMLDivElement>(null);

  const adminTeams = useMemo(
    () => teams.filter((team) => atLeast(team.role, 'admin')),
    [teams],
  );

  // A project is always created in the team that owns the current project/team.
  // When there is no active team yet (an empty workspace), fall back to the first
  // team the user can administer so the very first project can still be created.
  const activeTeam = activeTeamId
    ? teams.find((team) => team.id === activeTeamId) ?? null
    : null;
  const targetTeam = activeTeam ?? adminTeams[0] ?? null;
  const canCreateProject = targetTeam ? atLeast(targetTeam.role, 'admin') : false;
  const createTeamId = targetTeam ? String(targetTeam.id) : '';
  const createProjectHint = canCreateProject
    ? undefined
    : targetTeam
      ? `You need an admin role on ${targetTeam.name} to create a project`
      : 'Create a team before adding a project';

  // Projects are grouped by their owning team so the hierarchy is visible, and
  // teams without projects still appear so they can be switched to.
  const groups = useMemo<TeamGroup[]>(() => {
    const known = new Set(teams.map((team) => team.id));
    const result: TeamGroup[] = teams.map((team) => ({
      team,
      projects: projects.filter((project) => project.teamId === team.id),
    }));
    const orphans = projects.filter((project) => !known.has(project.teamId));
    if (orphans.length > 0) result.push({ team: null, projects: orphans });
    return result;
  }, [teams, projects]);

  useEffect(() => {
    if (!open) return;
    const onPointer = (event: MouseEvent) => {
      if (ref.current && !ref.current.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener('mousedown', onPointer);
    return () => document.removeEventListener('mousedown', onPointer);
  }, [open]);

  useEffect(() => {
    if (!open) {
      setMode('list');
      setError(null);
    }
  }, [open]);

  // Every time the create-project form opens, lock the team to the one that owns
  // the current project/team. The select is disabled, so this only has to react
  // to the surrounding context changing.
  useEffect(() => {
    if (!open || mode !== 'project' || !createTeamId) return;
    setTeamId(createTeamId);
  }, [open, mode, createTeamId]);

  function go(projectId: string) {
    setOpen(false);
    navigate(`/projects/${projectId}/entries`);
  }

  function goTeam(id: string) {
    setOpen(false);
    navigate(`/teams/${id}`);
  }

  async function onCreateProject(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const project = await createProject(teamId, slug.trim(), name.trim());
      go(project.id);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : apiErrorMessage(caught));
    } finally {
      setBusy(false);
    }
  }

  async function onCreateTeam(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createTeam(slug.trim(), name.trim());
      setMode('project');
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : apiErrorMessage(caught));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="project-switcher" ref={ref}>
      <button
        type="button"
        className="project-switcher__trigger"
        aria-haspopup="menu"
        aria-expanded={open}
        onClick={() => setOpen((value) => !value)}
      >
        <span className="project-switcher__mark" aria-hidden>
          {current
            ? current.name.slice(0, 1).toUpperCase()
            : currentTeam
              ? currentTeam.name.slice(0, 1).toUpperCase()
              : '·'}
        </span>
        <span className="project-switcher__label">
          <span className="project-switcher__name">
            {current?.name ?? currentTeam?.name ?? 'Select project'}
          </span>
          <span className="project-switcher__slug">
            {current?.slug ?? (currentTeam ? `${currentTeam.slug} · team` : 'no project')}
          </span>
        </span>
        <ChevronDownIcon size={16} />
      </button>

      {open ? (
        <div className="project-switcher__panel" role="menu">
          {mode === 'list' ? (
            <>
              <p className="project-switcher__heading">Workspace</p>
              {groups.length === 0 ? (
                <p className="ds-muted ds-small">No teams yet.</p>
              ) : (
                <div className="project-switcher__groups">
                  {groups.map(({ team, projects: teamProjects }) => (
                    <div key={team?.id ?? '__other__'} className="project-switcher__group">
                      {team ? (
                        <button
                          type="button"
                          className="project-switcher__team"
                          aria-current={team.id === activeTeamId}
                          onClick={() => goTeam(team.id)}
                          title={`Open ${team.name}`}
                        >
                          <UsersIcon size={14} />
                          <span className="project-switcher__team-name">{team.name}</span>
                          <span className="project-switcher__team-count">
                            {teamProjects.length}
                          </span>
                        </button>
                      ) : (
                        <p className="project-switcher__team project-switcher__team-name">Other</p>
                      )}
                      {teamProjects.length === 0 ? (
                        <p className="project-switcher__empty">No projects</p>
                      ) : (
                        <ul className="project-switcher__list">
                          {teamProjects.map((project) => (
                            <li key={project.id}>
                              <button
                                type="button"
                                className="project-switcher__item"
                                aria-current={project.id === currentId}
                                onClick={() => go(project.id)}
                              >
                                <span className="project-switcher__mark" aria-hidden>
                                  {project.name.slice(0, 1).toUpperCase()}
                                </span>
                                <span className="project-switcher__item-body">
                                  <span className="project-switcher__name">{project.name}</span>
                                  <span className="ds-muted ds-small">{project.slug}</span>
                                </span>
                                {project.role ? (
                                  <Badge tone="neutral">{roleLabel(project.role)}</Badge>
                                ) : null}
                              </button>
                            </li>
                          ))}
                        </ul>
                      )}
                    </div>
                  ))}
                </div>
              )}
              <div className="project-switcher__actions">
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={() => setMode('project')}
                  disabled={!canCreateProject}
                  title={createProjectHint}
                >
                  <PlusIcon size={15} />
                  New project
                </Button>
                <Button variant="ghost" size="sm" onClick={() => setMode('team')}>
                  <PlusIcon size={15} />
                  New team
                </Button>
              </div>
            </>
          ) : null}

          {mode === 'project' ? (
            <form className="project-switcher__form" onSubmit={onCreateProject}>
              <p className="project-switcher__heading">New project</p>
              {!canCreateProject ? (
                <Alert tone="warning">{createProjectHint}</Alert>
              ) : (
                <>
                  <SelectField
                    label="Team"
                    hint="Projects are created in the team that owns the current project."
                    value={teamId}
                    onChange={(event) => setTeamId(event.target.value)}
                    disabled
                    required
                  >
                    {targetTeam ? (
                      <option value={targetTeam.id}>{targetTeam.name}</option>
                    ) : null}
                  </SelectField>
                  <TextField
                    label="Slug"
                    value={slug}
                    onChange={(event) => setSlug(event.target.value)}
                    placeholder="checkout"
                    required
                  />
                  <TextField
                    label="Name"
                    value={name}
                    onChange={(event) => setName(event.target.value)}
                    placeholder="Checkout"
                    required
                  />
                </>
              )}
              {error ? <Alert tone="danger">{error}</Alert> : null}
              <Cluster justify="space-between">
                <Button type="button" variant="ghost" size="sm" onClick={() => setMode('list')}>
                  Back
                </Button>
                <Button type="submit" size="sm" loading={busy} disabled={!canCreateProject}>
                  Create project
                </Button>
              </Cluster>
            </form>
          ) : null}

          {mode === 'team' ? (
            <form className="project-switcher__form" onSubmit={onCreateTeam}>
              <p className="project-switcher__heading">New team</p>
              <TextField
                label="Slug"
                value={slug}
                onChange={(event) => setSlug(event.target.value)}
                placeholder="acme"
                required
              />
              <TextField
                label="Name"
                value={name}
                onChange={(event) => setName(event.target.value)}
                placeholder="Acme"
                required
              />
              {error ? <Alert tone="danger">{error}</Alert> : null}
              <Cluster justify="space-between">
                <Button type="button" variant="ghost" size="sm" onClick={() => setMode('list')}>
                  Back
                </Button>
                <Button type="submit" size="sm" loading={busy}>
                  Create team
                </Button>
              </Cluster>
            </form>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
