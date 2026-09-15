import { useState, type FormEvent } from 'react';
import { NavLink, useNavigate, useParams } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { Project, ProjectMember, ProjectTag } from '@api';
import {
  deleteProjectMutation,
  deleteProjectTagMutation,
  getProjectOptions,
  getProjectQueryKey,
  listProjectMembersOptions,
  listProjectMembersQueryKey,
  listProjectTagsOptions,
  listProjectTagsQueryKey,
  removeProjectMemberMutation,
  updateProjectMutation,
  upsertProjectMemberMutation,
  upsertProjectTagMutation,
} from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { asProjectId, asUserId } from '@api/routes';
import { MembersCard } from '../components/MembersCard';
import { PlusIcon, TrashIcon } from '../components/icons';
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
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import {
  canManageMembers,
  canManageProject,
  canManageTags,
  type Role,
} from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useProjectUserDirectory } from '../workspace/useUserDirectory';

type Tab = 'general' | 'members' | 'tags';

export function ProjectSettingsPage({ section: tab = 'general' }: { section?: Tab }) {
  const { project: projectParam } = useParams();
  const projectId = asProjectId(projectParam ?? '');
  const navigate = useNavigate();
  const { project: findProject, team: findTeam, reload: reloadWorkspace } = useWorkspace();
  const role = findProject(projectId)?.role ?? null;
  const canEditProject = canManageProject(role);
  const canEditMembers = canManageMembers(role);
  const canEditTags = canManageTags(role);
  const toast = useToast();
  const queryClient = useQueryClient();
  const directory = useProjectUserDirectory(projectId);

  const projectQuery = useQuery(getProjectOptions({ path: { project: projectId } }));
  const membersQuery = useQuery(listProjectMembersOptions({ path: { project: projectId } }));
  const tagsQuery = useQuery(listProjectTagsOptions({ path: { project: projectId } }));

  const project = projectQuery.data ?? null;
  const members = membersQuery.data?.members ?? [];
  const tags = tagsQuery.data?.tags ?? [];
  const loading = projectQuery.isPending || membersQuery.isPending || tagsQuery.isPending;
  const error = projectQuery.error ? apiErrorMessage(projectQuery.error) : null;

  // The general fields are drafts over the loaded project, so a refetch does not clobber
  // edits in progress.
  const [nameDraft, setNameDraft] = useState<string | null>(null);
  const [descriptionDraft, setDescriptionDraft] = useState<string | null>(null);
  const name = nameDraft ?? project?.name ?? '';
  const description = descriptionDraft ?? project?.description ?? '';
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [tagName, setTagName] = useState('');
  const [tagDisplay, setTagDisplay] = useState('');
  const [tagColor, setTagColor] = useState('');
  const [tagProtected, setTagProtected] = useState(false);
  const [tagPosition, setTagPosition] = useState('0');

  const saveGeneral = useMutation(updateProjectMutation());
  const removeProject = useMutation(deleteProjectMutation());
  const addMember = useMutation(upsertProjectMemberMutation());
  const removeMember = useMutation(removeProjectMemberMutation());
  const addTag = useMutation(upsertProjectTagMutation());
  const removeTag = useMutation(deleteProjectTagMutation());

  function onSaveGeneral(event: FormEvent) {
    event.preventDefault();
    saveGeneral.mutate(
      { path: { project: projectId }, body: { name, description: description || null } },
      {
        onSuccess: () => {
          setNameDraft(null);
          setDescriptionDraft(null);
          void queryClient.invalidateQueries({
            queryKey: getProjectQueryKey({ path: { project: projectId } }),
          });
          void reloadWorkspace();
          toast.success('Project updated.');
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onDeleteProject() {
    setConfirmDelete(false);
    removeProject.mutate(
      { path: { project: projectId } },
      {
        onSuccess: async () => {
          await reloadWorkspace();
          navigate('/', { replace: true });
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  async function onAddMember(userId: string, role: Role): Promise<boolean> {
    try {
      await addMember.mutateAsync({
        path: { project: projectId, user: asUserId(userId) },
        body: { role },
      });
      await queryClient.invalidateQueries({
        queryKey: listProjectMembersQueryKey({ path: { project: projectId } }),
      });
      return true;
    } catch (mutationError) {
      toast.error(apiErrorMessage(mutationError));
      return false;
    }
  }

  async function onRemoveMember(userId: string): Promise<boolean> {
    try {
      await removeMember.mutateAsync({ path: { project: projectId, user: asUserId(userId) } });
      await queryClient.invalidateQueries({
        queryKey: listProjectMembersQueryKey({ path: { project: projectId } }),
      });
      return true;
    } catch (mutationError) {
      toast.error(apiErrorMessage(mutationError));
      return false;
    }
  }

  function onAddTag(event: FormEvent) {
    event.preventDefault();
    const tag = tagName.trim().toLowerCase();
    if (!tag) {
      toast.error('Enter a channel key.');
      return;
    }
    addTag.mutate(
      {
        path: { project: projectId, tag },
        body: {
          displayName: tagDisplay || null,
          color: tagColor || null,
          protected: tagProtected,
          position: Number(tagPosition) || 0,
        },
      },
      {
        onSuccess: () => {
          void queryClient.invalidateQueries({
            queryKey: listProjectTagsQueryKey({ path: { project: projectId } }),
          });
          setTagName('');
          setTagDisplay('');
          setTagColor('');
          setTagProtected(false);
          setTagPosition('0');
          toast.success(`Saved release channel ${tag}.`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onDeleteTag(tag: string) {
    removeTag.mutate(
      { path: { project: projectId, tag } },
      {
        onSuccess: () => {
          void queryClient.invalidateQueries({
            queryKey: listProjectTagsQueryKey({ path: { project: projectId } }),
          });
          toast.success(`Removed release channel ${tag}.`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }

  if (!project) {
    return <Alert tone="danger">{error ?? 'Project not found.'}</Alert>;
  }

  const team = findTeam(project.teamId);

  return (
    <Stack gap={6}>
      <PageHeader
        title={`${project.name} settings`}
        description={`${project.name} · ${team?.name ?? 'Shared with me'}`}
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

      <nav className="settings-links" aria-label="Project settings sections">
        {([['general', 'General'], ['access', 'Access'], ['channels', 'Release channels']] as const).map(([path, label]) =>
          <NavLink key={path} to={`/projects/${projectId}/settings/${path}`} className={({ isActive }) => `app-nav__link${isActive ? ' app-nav__link--active' : ''}`}>{label}</NavLink>)}
      </nav>

      {tab === 'general' ? (
        <Card>
          <CardHeader
            title="General"
            description="Rename the project or remove it entirely."
          />
          <CardBody>
            <form onSubmit={onSaveGeneral}>
              <Stack gap={4}>
                <TextField
                  label="Name"
                  value={name}
                  onChange={(event) => setNameDraft(event.target.value)}
                  disabled={!canEditProject}
                  required
                />
                <TextField
                  label="Description"
                  value={description}
                  onChange={(event) => setDescriptionDraft(event.target.value)}
                  placeholder="Optional"
                  disabled={!canEditProject}
                />
                {canEditProject ? (
                  <Cluster justify="flex-start">
                    <Button type="submit" loading={saveGeneral.isPending}>
                      Save changes
                    </Button>
                  </Cluster>
                ) : (
                  <span className="ds-muted ds-small">
                    You have view-only access to this project.
                  </span>
                )}
              </Stack>
            </form>
          </CardBody>
        </Card>
      ) : null}

      {tab === 'general' && canEditProject ? (
        <Card className="danger-zone">
          <CardHeader
            title="Danger zone"
            description="Deleting a project permanently removes its entries, versions, release channels, and access settings."
            actions={
              <Button variant="danger" onClick={() => setConfirmDelete(true)}>
                <TrashIcon size={15} />
                Delete project
              </Button>
            }
          />
        </Card>
      ) : null}

      {tab === 'members' ? (
        <MembersCard
          description="Manage direct project access. Team members may also inherit a role; the highest applicable role takes effect."
          members={members}
          directory={directory}
          canManage={canEditMembers}
          addMember={onAddMember}
          removeMember={onRemoveMember}
          emptyTitle="No explicit members"
          emptyDescription="Everyone inherits their role from the team."
        />
      ) : null}

      {tab === 'tags' ? (
        <Card>
          <CardHeader
            title="Release channels"
            description="Use stable names such as Production, Staging, or Development to identify approved entry versions. Protected channels can only be moved by administrators."
          />
          {tags.length === 0 ? (
            <EmptyState title="No release channels" description="Create a channel, then assign it to an approved entry version." />
          ) : (
            <Table>
              <thead>
                <tr>
                  <th>Channel</th>
                  <th>Protection</th>
                  <th>Position</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {tags.map((tag) => (
                  <tr key={tag.name}>
                    <td>
                      <Badge tone="accent">{tag.displayName || tag.name}</Badge>
                      {tag.displayName ? (
                        <span className="ds-muted ds-small ds-mono"> {tag.name}</span>
                      ) : null}
                    </td>
                    <td>
                      {tag.protected ? (
                        <Badge tone="warning">protected</Badge>
                      ) : (
                        <span className="ds-muted ds-small">open</span>
                      )}
                    </td>
                    <td className="ds-muted ds-small">{tag.position}</td>
                    <td>
                      {canEditTags ? (
                        <Button variant="danger-ghost" size="sm" onClick={() => onDeleteTag(tag.name)}>
                          Remove
                        </Button>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </Table>
          )}
          {canEditTags ? (
            <CardBody>
              <form onSubmit={onAddTag}>
                <Stack gap={3}>
                  <Cluster gap={3} align="flex-end">
                    <TextField
                      label="Channel key"
                      value={tagName}
                      onChange={(event) => setTagName(event.target.value)}
                      placeholder="prod"
                    />
                    <TextField
                      label="Channel name"
                      value={tagDisplay}
                      onChange={(event) => setTagDisplay(event.target.value)}
                      placeholder="Production"
                    />
                    <TextField
                      label="Position"
                      className="app-field-xs"
                      type="number"
                      value={tagPosition}
                      onChange={(event) => setTagPosition(event.target.value)}
                    />
                    <TextField
                      label="Color"
                      className="app-field-xs"
                      value={tagColor}
                      onChange={(event) => setTagColor(event.target.value)}
                      placeholder="#22c55e"
                    />
                  </Cluster>
                  <label className="ds-check">
                    <input
                      type="checkbox"
                      checked={tagProtected}
                      onChange={(event) => setTagProtected(event.target.checked)}
                    />
                    <span>Protect channel (administrator-only changes)</span>
                  </label>
                  <Cluster>
                    <Button type="submit" variant="secondary" size="sm">
                      <PlusIcon size={15} />
                      Save channel
                    </Button>
                  </Cluster>
                </Stack>
              </form>
            </CardBody>
          ) : null}
        </Card>
      ) : null}

      <ConfirmDialog
        open={confirmDelete}
        tone="danger"
        title="Delete this project?"
        description={`Every entry, version, release channel, and access setting in ${project.name} will be permanently removed. This cannot be undone.`}
        confirmLabel="Delete project"
        onConfirm={onDeleteProject}
        onCancel={() => setConfirmDelete(false)}
      />
    </Stack>
  );
}
