import { useEffect, useMemo, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import {
  Alert,
  Badge,
  Button,
  Card,
  CardBody,
  EmptyState,
  PageHeader,
  Spinner,
  Stack,
  cx,
} from '../design-system';
import { ChevronRightIcon, LayersIcon, UsersIcon } from '../components/icons';
import { readLastLocation, resolveSelection, writeSelection } from '../workspace/navigation';
import { roleLabel } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';

/**
 * The workspace picker shown after sign-in.
 *
 * The chosen team and project are persisted per user, so returning users see
 * their last project ready to reopen, and switching scope is a deliberate trip
 * back here instead of an accidental click in the app chrome.
 */
export function HomePage() {
  const { me, teams, projects, loading, error, reload } = useWorkspace();
  const navigate = useNavigate();

  const sharedProjects = useMemo(
    () => projects.filter((project) => !teams.some((team) => team.id === project.teamId)),
    [projects, teams],
  );
  const saved = useMemo(
    () => (me ? resolveSelection(me.id, { projects, teams }) : null),
    [me, projects, teams],
  );
  const projectCounts = useMemo(() => {
    const counts = new Map<string, number>();
    for (const project of projects) {
      counts.set(project.teamId, (counts.get(project.teamId) ?? 0) + 1);
    }
    return counts;
  }, [projects]);

  const [teamId, setTeamId] = useState<string | null>(null);
  const [projectQuery, setProjectQuery] = useState('');
  const [initialized, setInitialized] = useState(false);

  useEffect(() => {
    if (initialized || loading || !me) return;
    // A saved shared-project scope has `teamId: null`, which must be preserved
    // rather than falling through to the first team.
    setTeamId(saved ? saved.teamId : teams[0]?.id ?? null);
    setInitialized(true);
  }, [initialized, loading, me, saved, teams]);

  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }

  if (error || !me) {
    return (
      <Stack gap={4}>
        <PageHeader title="Home" />
        <Alert tone="danger">
          {error ?? 'Unable to load your teams.'}
          <Button variant="secondary" onClick={() => void reload()}>
            Try again
          </Button>
        </Alert>
      </Stack>
    );
  }

  // Wait for the saved selection to be restored so the picker does not flash
  // the wrong team as active.
  if (!initialized) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }

  const activeTeam = teamId === null ? null : teams.find((team) => team.id === teamId) ?? null;
  const scopedProjects =
    teamId === null ? sharedProjects : projects.filter((project) => project.teamId === teamId);
  const visibleProjects = scopedProjects.filter((project) => {
    const query = projectQuery.trim().toLocaleLowerCase();
    return !query || project.name.toLocaleLowerCase().includes(query) || project.slug.toLocaleLowerCase().includes(query);
  });
  const savedProject = saved
    ? projects.find((project) => project.id === saved.projectId) ?? null
    : null;
  const savedTeamName = saved?.teamId
    ? teams.find((team) => team.id === saved.teamId)?.name
    : 'Shared with me';

  function openProject(projectId: string) {
    if (!me) return;
    writeSelection(me.id, { teamId, projectId });
    // Resume the last screen in that project (filters, section) when possible.
    const last = readLastLocation(me.id, { projects, teams });
    const target =
      last && last.startsWith(`/projects/${projectId}/`)
        ? last
        : `/projects/${projectId}/entries`;
    navigate(target);
  }

  return (
    <Stack gap={6}>
      <PageHeader
        title="Home"
        description="Pick a team, then open a project."
        actions={
          <Link className="home-manage-link" to="/teams">
            <UsersIcon size={15} />
            Manage teams
          </Link>
        }
      />

      {savedProject ? (
        <Card className="home-continue-card">
          <CardBody>
            <div className="home-continue">
              <span className="home-continue__mark" aria-hidden>
                <LayersIcon size={18} />
              </span>
              <div className="home-continue__text">
                <span className="home-continue__label">Continue where you left off</span>
                <strong className="home-continue__name">{savedProject.name}</strong>
                <span className="ds-muted ds-small">{savedTeamName}</span>
              </div>
              <Button onClick={() => openProject(savedProject.id)}>Continue in {savedProject.name}</Button>
            </div>
          </CardBody>
        </Card>
      ) : null}

      <div className="home-picker">
        <nav className="home-picker__teams" aria-label="Teams">
          <p className="home-picker__heading">Teams</p>
          {teams.map((team) => {
            const count = projectCounts.get(team.id) ?? 0;
            return (
              <button
                key={team.id}
                type="button"
                className={cx('home-team', teamId === team.id && 'home-team--active')}
                aria-pressed={teamId === team.id}
                onClick={() => { setTeamId(team.id); setProjectQuery(''); }}
              >
                <span className="home-team__mark" aria-hidden>
                  {team.name.slice(0, 1).toUpperCase()}
                </span>
                <span className="home-team__body">
                  <span className="home-team__name">{team.name}</span>
                  <span className="home-team__sub">
                    {count} {count === 1 ? 'project' : 'projects'}
                  </span>
                </span>
                <Badge tone="neutral">{roleLabel(team.role)}</Badge>
              </button>
            );
          })}
          {sharedProjects.length > 0 ? (
            <button
              type="button"
              className={cx('home-team', teamId === null && 'home-team--active')}
              aria-pressed={teamId === null}
              onClick={() => { setTeamId(null); setProjectQuery(''); }}
            >
              <span className="home-team__mark home-team__mark--shared" aria-hidden>
                <LayersIcon size={15} />
              </span>
              <span className="home-team__body">
                <span className="home-team__name">Shared with me</span>
                <span className="home-team__sub">
                  {sharedProjects.length} {sharedProjects.length === 1 ? 'project' : 'projects'}
                </span>
              </span>
            </button>
          ) : null}
          {teams.length === 0 && sharedProjects.length === 0 ? (
            <p className="ds-muted ds-small">No teams yet.</p>
          ) : null}
        </nav>

        <section className="home-picker__projects" aria-label="Projects">
          <div className="home-picker__project-header">
            <p className="home-picker__heading">
              {activeTeam ? `Projects in ${activeTeam.name}` : 'Shared projects'}
            </p>
            {scopedProjects.length > 3 ? (
              <label className="home-project-search">
                <span className="api-keys-sr-only">Search projects</span>
                <input
                  className="ds-input"
                  type="search"
                  value={projectQuery}
                  onChange={(event) => setProjectQuery(event.target.value)}
                  placeholder="Search projects…"
                />
              </label>
            ) : null}
          </div>
          {scopedProjects.length === 0 ? (
            <EmptyState
              title="No projects here"
              description={
                teamId === null
                  ? 'Projects shared directly with you appear here.'
                  : 'This team has no projects yet.'
              }
              action={
                activeTeam ? (
                  <Link className="ds-button ds-button--secondary ds-button--md" to={`/teams/${activeTeam.id}/projects`}>Go to team projects</Link>
                ) : undefined
              }
            />
          ) : (
            visibleProjects.length === 0 ? (
              <EmptyState title="No matching projects" description="Try a different project name or key." />
            ) : <ul className="home-projects">
              {visibleProjects.map((project) => (
                <li key={project.id}>
                  <button
                    type="button"
                    className="home-project"
                    onClick={() => openProject(project.id)}
                  >
                    <span className="home-project__mark" aria-hidden>
                      <LayersIcon size={18} />
                    </span>
                    <span className="home-project__body">
                      <strong>{project.name}</strong>
                      <span className="ds-muted ds-small ds-mono">{project.slug}</span>
                    </span>
                    <Badge tone="neutral">{roleLabel(project.role)}</Badge>
                    <ChevronRightIcon size={16} className="home-project__chevron" />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>
    </Stack>
  );
}
