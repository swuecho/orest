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
import { PlusIcon, TrashIcon, UsersIcon } from '../components/icons';
import {
  Alert,
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  EmptyState,
  SelectField,
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import {
  ASSIGNABLE_ROLES,
  canDeleteTeam,
  canManageTeam,
  roleLabel,
} from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useTeamUserDirectory } from '../workspace/useUserDirectory';

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function TeamPage() {
  const { team: teamParam } = useParams();
  const teamId = Number(teamParam);
  const navigate = useNavigate();
  const { team: findTeam, createProject, reload } = useWorkspace();
  const role = findTeam(teamId)?.role ?? null;
  const canManage = canManageTeam(role);
  const canDelete = canDeleteTeam(role);
  const toast = useToast();
  const directory = useTeamUserDirectory(teamId);

  const [team, setTeam] = useState<Team | null>(null);
  const [members, setMembers] = useState<TeamMember[]>([]);
  const [projects, setProjects] = useState<Project[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [name, setName] = useState('');
  const [savingName, setSavingName] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [memberId, setMemberId] = useState('');
  const [memberRole, setMemberRole] = useState('member');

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
    const result = await updateTeam({ path: { team: teamId }, body: { name } });
    setSavingName(false);
    if (result.data) {
      setTeam(result.data);
      await reload();
      toast.success('Team renamed.');
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onDeleteTeam() {
    setConfirmDelete(false);
    const result = await deleteTeam({ path: { team: teamId } });
    if (result.error) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    await reload();
    navigate('/', { replace: true });
  }

  async function onAddMember(event: FormEvent) {
    event.preventDefault();
    const userId = Number(memberId);
    if (!Number.isInteger(userId) || userId < 1) {
      toast.error('Enter a numeric user id.');
      return;
    }
    const result = await upsertTeamMember({
      path: { team: teamId, user: userId },
      body: { role: memberRole },
    });
    if (result.data) {
      setMembers(result.data.members);
      setMemberId('');
      await reload();
      toast.success(`Saved member #${userId}.`);
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onRemoveMember(userId: number) {
    const result = await removeTeamMember({ path: { team: teamId, user: userId } });
    if (result.error) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    const listed = await listTeamMembers({ path: { team: teamId } });
    setMembers(listed.data?.members ?? []);
    await reload();
    toast.success(`Removed member #${userId}.`);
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
        actions={
          canDelete ? (
            <Button variant="danger-ghost" onClick={() => setConfirmDelete(true)}>
              <TrashIcon size={15} />
              Delete team
            </Button>
          ) : null
        }
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

      <Card>
        <CardHeader title="Team" description="Renaming the team does not change its slug." />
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

      <Card>
        <CardHeader title="Members" description="Team roles apply to every project in the team." />
        {members.length === 0 ? (
          <EmptyState icon={<UsersIcon size={20} />} title="No members" />
        ) : (
          <Table>
            <thead>
              <tr>
                <th>User</th>
                <th>Role</th>
                <th>Added</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {members.map((member) => (
                <tr key={member.userId}>
                  <td>{directory.name(member.userId)}</td>
                  <td>
                    <Badge tone="neutral">{roleLabel(member.role)}</Badge>
                  </td>
                  <td className="ds-muted ds-small">{formatDate(member.createdAt)}</td>
                  <td>
                    {canManage ? (
                      <Button
                        variant="danger-ghost"
                        size="sm"
                        onClick={() => onRemoveMember(member.userId)}
                      >
                        Remove
                      </Button>
                    ) : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </Table>
        )}
        {canManage ? (
          <CardBody>
            <form onSubmit={onAddMember}>
              <Cluster gap={3} align="flex-end">
                <TextField
                  label="User id"
                  value={memberId}
                  onChange={(event) => setMemberId(event.target.value)}
                  placeholder="42"
                />
                <SelectField
                  label="Role"
                  value={memberRole}
                  onChange={(event) => setMemberRole(event.target.value)}
                >
                  {ASSIGNABLE_ROLES.map((value) => (
                    <option key={value} value={value}>
                      {roleLabel(value)}
                    </option>
                  ))}
                </SelectField>
                <Button type="submit" variant="secondary">
                  <PlusIcon size={15} />
                  Add member
                </Button>
              </Cluster>
            </form>
          </CardBody>
        ) : null}
      </Card>

      <Card>
        <CardHeader title="Projects" description="Every project owned by this team." />
        {projects.length === 0 ? (
          <EmptyState title="No projects" description="Create the first project." />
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
