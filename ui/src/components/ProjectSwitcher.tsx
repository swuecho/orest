import { useEffect, useRef, useState, type FormEvent } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import { apiErrorMessage } from '../api/errors';
import { Alert, Badge, Button, Cluster, SelectField, TextField } from '../design-system';
import { atLeast, roleLabel } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronDownIcon, PlusIcon } from './icons';

type Mode = 'list' | 'project' | 'team';

export function ProjectSwitcher() {
  const { projects, teams, createProject, createTeam } = useWorkspace();
  const navigate = useNavigate();
  const params = useParams();
  const currentId = params.project ? Number(params.project) : null;
  const current = currentId !== null ? projects.find((item) => item.id === currentId) ?? null : null;

  const [open, setOpen] = useState(false);
  const [mode, setMode] = useState<Mode>('list');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [teamId, setTeamId] = useState('');
  const [slug, setSlug] = useState('');
  const [name, setName] = useState('');
  const ref = useRef<HTMLDivElement>(null);

  const adminTeams = teams.filter((team) => atLeast(team.role, 'admin'));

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
      return;
    }
    if (mode === 'project' && !teamId && adminTeams[0]) setTeamId(String(adminTeams[0].id));
  }, [open, mode, teamId, adminTeams]);

  function go(projectId: number) {
    setOpen(false);
    navigate(`/projects/${projectId}/entries`);
  }

  async function onCreateProject(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const project = await createProject(Number(teamId), slug.trim(), name.trim());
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
          {current ? current.name.slice(0, 1).toUpperCase() : '·'}
        </span>
        <span className="project-switcher__label">
          <span className="project-switcher__name">{current?.name ?? 'Select project'}</span>
          <span className="project-switcher__slug">{current?.slug ?? 'no project'}</span>
        </span>
        <ChevronDownIcon size={16} />
      </button>

      {open ? (
        <div className="project-switcher__panel" role="menu">
          {mode === 'list' ? (
            <>
              <p className="project-switcher__heading">Projects</p>
              {projects.length === 0 ? (
                <p className="ds-muted ds-small">No projects yet.</p>
              ) : (
                <ul className="project-switcher__list">
                  {projects.map((project) => (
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
              <div className="project-switcher__actions">
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={() => setMode('project')}
                  disabled={adminTeams.length === 0}
                  title={
                    adminTeams.length === 0
                      ? 'You need an admin role on a team to create a project'
                      : undefined
                  }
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
              {adminTeams.length === 0 ? (
                <Alert tone="warning">
                  You need an admin role on a team to create a project.
                </Alert>
              ) : (
                <>
                  <SelectField
                    label="Team"
                    value={teamId}
                    onChange={(event) => setTeamId(event.target.value)}
                    required
                  >
                    {adminTeams.map((team) => (
                      <option key={team.id} value={team.id}>
                        {team.name}
                      </option>
                    ))}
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
                <Button type="submit" size="sm" loading={busy} disabled={adminTeams.length === 0}>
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
