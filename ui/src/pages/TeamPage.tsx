import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import {
  deleteTeam,
  getTeam,
  listTeamMembers,
  listTeamProjects,
  removeTeamMember,
  updateTeam,
  upsertTeamMember,
  type Project,
  type Team,
  type TeamMember,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import { useApi } from '../api/useApi';
import { MembersCard } from '../components/MembersCard';
import { PlusIcon, TrashIcon } from '../components/icons';
import {
  Alert,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  EmptyState,
  SegmentedControl,
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import { canDeleteTeam, canManageTeam } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useTeamUserDirectory } from '../workspace/useUserDirectory';

type Tab = 'projects' | 'people' | 'settings';

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function TeamPage() {
  const { team: teamParam } = useParams();
  const teamId = teamParam ?? '';
  const navigate = useNavigate();
  const { team: findTeam, createProject, reload } = useWorkspace();
  const role = findTeam(teamId)?.role ?? null;
  const canManage = canManageTeam(role);
  const canDelete = canDeleteTeam(role);
  const toast = useToast();
  const api = useApi();
  const directory = useTeamUserDirectory(teamId);

  const [tab, setTab] = useState<Tab>('projects');
  const [team, setTeam] = useState<Team | null>(null);
  const [members, setMembers] = useState<TeamMember[]>([]);
  const [projects, setProjects] = useState<Project[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [name, setName] = useState('');
  const [savingName, setSavingName] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [projectSlug, setProjectSlug] = useState('');
  const [projectName, setProjectName] = useState('');

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const [teamResult, membersResult, projectsResult] = await Promise.all([
      getTeam({ path: { team: teamId } }),
      listTeamMembers({ path: { team: teamId } }),
      listTeamProjects({ path: { team: teamId } }),
    ]);
    if (!teamResult.data) {
      setError(apiErrorMessage(teamResult.error));
      setLoading(false);
      return;
    }
    setTeam(teamResult.data);
    setName(teamResult.data.name);
    setMembers(membersResult.data?.members ?? []);
    setProjects(projectsResult.data?.projects ?? []);
    setLoading(false);
  }, [teamId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function onRename(event: FormEvent) {
    event.preventDefault();
    setSavingName(true);
    const result = await api(updateTeam({ path: { team: teamId }, body: { name } }));
    setSavingName(false);
    if (!result) return;
    setTeam(result.data);
    await reload();
    toast.success('Team renamed.');
  }

  async function onDeleteTeam() {
    setConfirmDelete(false);
    const result = await api(deleteTeam({ path: { team: teamId } }));
    if (!result) return;
    await reload();
    navigate('/', { replace: true });
  }

  async function onAddMember(userId: string, role: string): Promise<boolean> {
    const result = await api(
      upsertTeamMember({
        path: { team: teamId, user: userId },
        body: { role },
      }),
    );
    if (!result) return false;
    setMembers(result.data.members);
    await reload();
    return true;
  }

  async function onRemoveMember(userId: string): Promise<boolean> {
    const result = await api(removeTeamMember({ path: { team: teamId, user: userId } }));
    if (!result) return false;
    const listed = await listTeamMembers({ path: { team: teamId } });
    setMembers(listed.data?.members ?? []);
    await reload();
    return true;
  }

  async function onCreateProject(event: FormEvent) {
    event.preventDefault();
    try {
      const project = await createProject(teamId, projectSlug.trim(), projectName.trim());
      navigate(`/projects/${project.id}/entries`);
    } catch (caught) {
      toast.error(caught instanceof Error ? caught.message : apiErrorMessage(caught));
    }
  }

  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }

  if (!team) {
    return <Alert tone="danger">{error ?? 'Team not found.'}</Alert>;
  }

  return (
    <Stack gap={6}>
      <PageHeader
        title={team.name}
        description={`${team.slug}${team.isPersonal ? ' · personal' : ''}`}
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

      <SegmentedControl
        value={tab}
        onChange={setTab}
        ariaLabel="Team sections"
        options={[
          { value: 'projects', label: 'Projects' },
          { value: 'people', label: 'People' },
          { value: 'settings', label: 'Settings' },
        ]}
      />

      {tab === 'projects' ? (
        <Card>
          <CardHeader
            title="Projects"
            description="Every project owned by this team. Team roles apply to all of them."
          />
          {projects.length === 0 ? (
            <EmptyState
              title="No projects"
              description={
                canManage ? 'Create the first project below.' : 'Nothing has been created yet.'
              }
            />
          ) : (
            <Table>
              <thead>
                <tr>
                  <th>Name</th>
                  <th>Slug</th>
                  <th>Created</th>
                </tr>
              </thead>
              <tbody>
                {projects.map((project) => (
                  <tr key={project.id}>
                    <td>
                      <Link to={`/projects/${project.id}/entries`}>{project.name}</Link>
                    </td>
                    <td className="ds-muted ds-mono ds-small">{project.slug}</td>
                    <td className="ds-muted ds-small">{formatDate(project.createdAt)}</td>
                  </tr>
                ))}
              </tbody>
            </Table>
          )}
          {canManage ? (
            <CardBody>
              <form onSubmit={onCreateProject}>
                <Cluster gap={3} align="flex-end">
                  <TextField
                    label="Slug"
                    value={projectSlug}
                    onChange={(event) => setProjectSlug(event.target.value)}
                    placeholder="checkout"
                  />
                  <TextField
                    label="Name"
                    value={projectName}
                    onChange={(event) => setProjectName(event.target.value)}
                    placeholder="Checkout"
                  />
                  <Button type="submit" variant="secondary">
                    <PlusIcon size={15} />
                    New project
                  </Button>
                </Cluster>
              </form>
            </CardBody>
          ) : null}
        </Card>
      ) : null}

      {tab === 'people' ? (
        <MembersCard
          title="People"
          description="Team roles apply to every project in the team."
          members={members}
          directory={directory}
          canManage={canManage}
          addMember={onAddMember}
          removeMember={onRemoveMember}
        />
      ) : null}

      {tab === 'settings' ? (
        <>
          <Card>
            <CardHeader title="General" description="Renaming the team does not change its slug." />
            <CardBody>
              <form onSubmit={onRename}>
                <Cluster gap={3} align="flex-end">
                  <TextField
                    label="Name"
                    className="entry-grow"
                    value={name}
                    onChange={(event) => setName(event.target.value)}
                    disabled={!canManage}
                    required
                  />
                  {canManage ? (
                    <Button type="submit" loading={savingName}>
                      Save
                    </Button>
                  ) : (
                    <span className="ds-muted ds-small">View only</span>
                  )}
                </Cluster>
              </form>
            </CardBody>
          </Card>

          {canDelete ? (
            <Card>
              <CardHeader
                title="Danger zone"
                description="Deleting the team removes all of its projects, entries, and versions."
              />
              <CardBody>
                <Button variant="danger-ghost" onClick={() => setConfirmDelete(true)}>
                  <TrashIcon size={15} />
                  Delete team
                </Button>
              </CardBody>
            </Card>
          ) : null}
        </>
      ) : null}

      <ConfirmDialog
        open={confirmDelete}
        tone="danger"
        title="Delete this team?"
        description="The team and all of its projects, entries, and versions are removed. This cannot be undone."
        confirmLabel="Delete team"
        onConfirm={onDeleteTeam}
        onCancel={() => setConfirmDelete(false)}
      />
    </Stack>
  );
}
