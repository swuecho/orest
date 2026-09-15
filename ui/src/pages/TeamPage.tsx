import { useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { Project, Team, TeamMember } from '@api';
import {
  deleteTeamMutation,
  getTeamOptions,
  getTeamQueryKey,
  listTeamMembersOptions,
  listTeamMembersQueryKey,
  listTeamProjectsOptions,
  removeTeamMemberMutation,
  updateTeamMutation,
  upsertTeamMemberMutation,
} from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { asTeamId, asUserId } from '@api/routes';
import { MembersCard } from '../components/MembersCard';
import { PlusIcon, TrashIcon } from '../components/icons';
import { formatDateTime } from '../lib/format';
import {
  Alert,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  EmptyState,
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import { canDeleteTeam, canManageTeam, type Role } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useTeamUserDirectory } from '../workspace/useUserDirectory';

type Tab = 'projects' | 'people' | 'settings';

export function TeamPage({ section: tab = 'projects' }: { section?: Tab }) {
  const { team: teamParam } = useParams();
  const teamId = asTeamId(teamParam ?? '');
  const navigate = useNavigate();
  const { team: findTeam, reload } = useWorkspace();
  const role = findTeam(teamId)?.role ?? null;
  const canManage = canManageTeam(role);
  const canDelete = canDeleteTeam(role);
  const toast = useToast();
  const queryClient = useQueryClient();
  const directory = useTeamUserDirectory(teamId);

  const teamQuery = useQuery(getTeamOptions({ path: { team: teamId } }));
  const membersQuery = useQuery(listTeamMembersOptions({ path: { team: teamId } }));
  const projectsQuery = useQuery(listTeamProjectsOptions({ path: { team: teamId } }));

  const team = teamQuery.data ?? null;
  const members = membersQuery.data?.members ?? [];
  const projects = projectsQuery.data?.projects ?? [];
  const loading = teamQuery.isPending || membersQuery.isPending || projectsQuery.isPending;
  const error = teamQuery.error ? apiErrorMessage(teamQuery.error) : null;

  // The name field is a draft over the loaded team, so a refetch does not clobber edits.
  const [nameDraft, setNameDraft] = useState<string | null>(null);
  const name = nameDraft ?? team?.name ?? '';
  const [confirmDelete, setConfirmDelete] = useState(false);

  const renameTeam = useMutation(updateTeamMutation());
  const removeTeam = useMutation(deleteTeamMutation());
  const addMember = useMutation(upsertTeamMemberMutation());
  const removeMember = useMutation(removeTeamMemberMutation());

  function onRename(event: FormEvent) {
    event.preventDefault();
    renameTeam.mutate(
      { path: { team: teamId }, body: { name } },
      {
        onSuccess: () => {
          setNameDraft(null);
          void queryClient.invalidateQueries({
            queryKey: getTeamQueryKey({ path: { team: teamId } }),
          });
          void reload();
          toast.success('Team renamed.');
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onDeleteTeam() {
    setConfirmDelete(false);
    removeTeam.mutate(
      { path: { team: teamId } },
      {
        onSuccess: async () => {
          await reload();
          navigate('/', { replace: true });
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  async function onAddMember(userId: string, role: Role): Promise<boolean> {
    try {
      await addMember.mutateAsync({ path: { team: teamId, user: asUserId(userId) }, body: { role } });
      await queryClient.invalidateQueries({
        queryKey: listTeamMembersQueryKey({ path: { team: teamId } }),
      });
      await reload();
      return true;
    } catch (mutationError) {
      toast.error(apiErrorMessage(mutationError));
      return false;
    }
  }

  async function onRemoveMember(userId: string): Promise<boolean> {
    try {
      await removeMember.mutateAsync({ path: { team: teamId, user: asUserId(userId) } });
      await queryClient.invalidateQueries({
        queryKey: listTeamMembersQueryKey({ path: { team: teamId } }),
      });
      await reload();
      return true;
    } catch (mutationError) {
      toast.error(apiErrorMessage(mutationError));
      return false;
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
        title={tab === 'projects' ? 'Projects' : tab === 'people' ? 'Members' : 'Team settings'}
        description={`${team.name}${team.isPersonal ? ' · Personal team' : ' · Team'}`}
        actions={
          tab === 'projects' && canManage ? (
            <Link className="ds-button ds-button--primary ds-button--md" to={`/teams/${teamId}/projects/new`}>
              <PlusIcon size={16} />
              New project
            </Link>
          ) : undefined
        }
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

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
                canManage ? 'Create the first project for this team.' : 'Nothing has been created yet.'
              }
              action={
                canManage ? (
                  <Link className="ds-button ds-button--primary ds-button--md" to={`/teams/${teamId}/projects/new`}>
                    <PlusIcon size={16} />
                    New project
                  </Link>
                ) : undefined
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
                    <td className="ds-muted ds-small"><time dateTime={project.createdAt}>{formatDateTime(project.createdAt)}</time></td>
                  </tr>
                ))}
              </tbody>
            </Table>
          )}
        </Card>
      ) : null}

      {tab === 'people' ? (
        <MembersCard
          title="Members"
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
                    onChange={(event) => setNameDraft(event.target.value)}
                    disabled={!canManage}
                    required
                  />
                  {canManage ? (
                    <Button type="submit" loading={renameTeam.isPending}>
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
