import { useNavigate } from 'react-router-dom';
import { cx } from '../design-system';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { ChevronDownIcon, ChevronRightIcon } from './icons';

/**
 * Where the user is in the Team → Project hierarchy.
 *
 * `directory` is the registry root (All teams), `shared` collects projects the
 * user can reach without team membership, and `team` is a specific team.
 */
export type WorkspaceScope =
  | { kind: 'directory' }
  | { kind: 'shared' }
  | { kind: 'team'; teamId: string };

/**
 * A persistent, two-level switcher that reads as `Team ▸ Project`.
 *
 * Keeping both selectors next to each other (rather than in separate menus)
 * makes the parent/child relationship between a team and its projects explicit.
 * The project selector is only shown while a project is open: team management
 * (Projects/Members/Settings) is not project-scoped and should not imply one.
 */
export function ScopeSwitcher({ scope, projectId }: { scope: WorkspaceScope; projectId?: string }) {
  const { projects, teams } = useWorkspace();
  const navigate = useNavigate();

  const teamValue =
    scope.kind === 'directory' ? 'all' : scope.kind === 'shared' ? 'shared' : scope.teamId;

  const scopedProjects =
    scope.kind === 'shared'
      ? projects.filter((project) => !teams.some((team) => team.id === project.teamId))
      : scope.kind === 'team'
        ? projects.filter((project) => project.teamId === scope.teamId)
        : [];

  function onTeamChange(value: string) {
    if (value === 'all') navigate('/teams');
    else if (value === 'shared') navigate('/shared-projects');
    else navigate(`/teams/${value}/projects`);
  }

  return (
    <div className="shell-scope" role="group" aria-label="Team and project">
      <label
        className={cx('shell-scope__field', projectId && 'shell-scope__field--parent')}
      >
        <span className="shell-scope__caption">Team</span>
        <span className="shell-scope__select-wrap">
          <select
            className="shell-scope__select"
            value={teamValue}
            onChange={(event) => onTeamChange(event.target.value)}
            aria-label="Team"
          >
            <option value="all">All teams</option>
            {teams.map((team) => (
              <option key={team.id} value={team.id}>
                {team.name}
              </option>
            ))}
            <option value="shared">Shared with me</option>
          </select>
          <ChevronDownIcon size={14} className="shell-scope__chevron" />
        </span>
      </label>

      {projectId ? (
        <>
          <ChevronRightIcon size={16} className="shell-scope__sep" />
          <label className="shell-scope__field">
            <span className="shell-scope__caption">Project</span>
            <span className="shell-scope__select-wrap">
              <select
                className="shell-scope__select"
                value={projectId}
                onChange={(event) => {
                  if (event.target.value) navigate(`/projects/${event.target.value}/entries`);
                }}
                aria-label="Project"
              >
                {scopedProjects.map((project) => (
                  <option key={project.id} value={project.id}>
                    {project.name}
                  </option>
                ))}
              </select>
              <ChevronDownIcon size={14} className="shell-scope__chevron" />
            </span>
          </label>
        </>
      ) : null}
    </div>
  );
}
