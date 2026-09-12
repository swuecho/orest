import { useCallback, useEffect, useState, type FormEvent } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import {
  deleteProject,
  deleteProjectTag,
  getProject,
  listProjectMembers,
  listProjectTags,
  removeProjectMember,
  updateProject,
  upsertProjectMember,
  upsertProjectTag,
  type Project,
  type ProjectMember,
  type ProjectTag,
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
  SegmentedControl,
  SelectField,
  Spinner,
  Stack,
  Table,
  TextField,
  PageHeader,
  useToast,
} from '../design-system';
import { ASSIGNABLE_ROLES, canManageMembers, canManageProject, canManageTags, roleLabel } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useProjectUserDirectory } from '../workspace/useUserDirectory';

type Tab = 'general' | 'members' | 'tags';

function formatDate(value: string): string {
  return new Date(value).toLocaleString();
}

export function ProjectSettingsPage() {
  const { project: projectParam } = useParams();
  const projectId = Number(projectParam);
  const navigate = useNavigate();
  const { project: findProject, team: findTeam, reload: reloadWorkspace } = useWorkspace();
  const role = findProject(projectId)?.role ?? null;
  const canEditProject = canManageProject(role);
  const canEditMembers = canManageMembers(role);
  const canEditTags = canManageTags(role);
  const toast = useToast();
  const directory = useProjectUserDirectory(projectId);

  const [tab, setTab] = useState<Tab>('general');
  const [project, setProject] = useState<Project | null>(null);
  const [members, setMembers] = useState<ProjectMember[]>([]);
  const [tags, setTags] = useState<ProjectTag[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [name, setName] = useState('');
  const [description, setDescription] = useState('');
  const [savingGeneral, setSavingGeneral] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [memberId, setMemberId] = useState('');
  const [memberRole, setMemberRole] = useState('member');

  const [tagName, setTagName] = useState('');
  const [tagDisplay, setTagDisplay] = useState('');
  const [tagColor, setTagColor] = useState('');
  const [tagProtected, setTagProtected] = useState(false);
  const [tagPosition, setTagPosition] = useState('0');

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const [projectResult, membersResult, tagsResult] = await Promise.all([
      getProject({ path: { project: projectId } }),
      listProjectMembers({ path: { project: projectId } }),
      listProjectTags({ path: { project: projectId } }),
    ]);
    if (!projectResult.data) {
      setError(apiErrorMessage(projectResult.error));
      setLoading(false);
      return;
    }
    setProject(projectResult.data);
    setName(projectResult.data.name);
    setDescription(projectResult.data.description ?? '');
    setMembers(membersResult.data?.members ?? []);
    setTags(tagsResult.data?.tags ?? []);
    setLoading(false);
  }, [projectId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function onSaveGeneral(event: FormEvent) {
    event.preventDefault();
    setSavingGeneral(true);
    const result = await updateProject({
      path: { project: projectId },
      body: { name, description: description || null },
    });
    setSavingGeneral(false);
    if (result.data) {
      setProject(result.data);
      await reloadWorkspace();
      toast.success('Project updated.');
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onDeleteProject() {
    setConfirmDelete(false);
    const result = await deleteProject({ path: { project: projectId } });
    if (result.error) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    await reloadWorkspace();
    navigate('/', { replace: true });
  }

  async function onAddMember(event: FormEvent) {
    event.preventDefault();
    const userId = Number(memberId);
    if (!Number.isInteger(userId) || userId < 1) {
      toast.error('Enter a numeric user id.');
      return;
    }
    const result = await upsertProjectMember({
      path: { project: projectId, user: userId },
      body: { role: memberRole },
    });
    if (result.data) {
      setMembers(result.data.members);
      setMemberId('');
      toast.success(`Saved member #${userId}.`);
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onRemoveMember(userId: number) {
    const result = await removeProjectMember({ path: { project: projectId, user: userId } });
    if (result.error) toast.error(apiErrorMessage(result.error));
    else {
      const listed = await listProjectMembers({ path: { project: projectId } });
      setMembers(listed.data?.members ?? []);
      toast.success(`Removed member #${userId}.`);
    }
  }

  async function onAddTag(event: FormEvent) {
    event.preventDefault();
    const name = tagName.trim().toLowerCase();
    if (!name) {
      toast.error('Enter a tag name.');
      return;
    }
    const result = await upsertProjectTag({
      path: { project: projectId, tag: name },
      body: {
        displayName: tagDisplay || null,
        color: tagColor || null,
        protected: tagProtected,
        position: Number(tagPosition) || 0,
      },
    });
    if (result.data) {
      const listed = await listProjectTags({ path: { project: projectId } });
      setTags(listed.data?.tags ?? []);
      setTagName('');
      setTagDisplay('');
      setTagColor('');
      setTagProtected(false);
      setTagPosition('0');
      toast.success(`Saved tag ${name}.`);
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onDeleteTag(name: string) {
    const result = await deleteProjectTag({ path: { project: projectId, tag: name } });
    if (result.error) toast.error(apiErrorMessage(result.error));
    else {
      const listed = await listProjectTags({ path: { project: projectId } });
      setTags(listed.data?.tags ?? []);
      toast.success(`Removed tag ${name}.`);
    }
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
        description={`${project.slug} · ${team?.name ?? 'team'}`}
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

      <SegmentedControl
        value={tab}
        onChange={setTab}
        ariaLabel="Settings sections"
        options={[
          { value: 'general', label: 'General' },
          { value: 'members', label: 'Members' },
          { value: 'tags', label: 'Tags' },
        ]}
      />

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
                  onChange={(event) => setName(event.target.value)}
                  disabled={!canEditProject}
                  required
                />
                <TextField
                  label="Description"
                  value={description}
                  onChange={(event) => setDescription(event.target.value)}
                  placeholder="Optional"
                  disabled={!canEditProject}
                />
                {canEditProject ? (
                  <Cluster justify="space-between">
                    <Button type="submit" loading={savingGeneral}>
                      Save
                    </Button>
                    <Button variant="danger-ghost" onClick={() => setConfirmDelete(true)}>
                      <TrashIcon size={15} />
                      Delete project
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

      {tab === 'members' ? (
        <Card>
          <CardHeader
            title="Members"
            description="Project roles override team roles and only widen access."
          />
          {members.length === 0 ? (
            <EmptyState icon={<UsersIcon size={20} />} title="No explicit members" />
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
                      {canEditMembers ? (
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
          {canEditMembers ? (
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
      ) : null}

      {tab === 'tags' ? (
        <Card>
          <CardHeader
            title="Tag catalogue"
            description="Protected tags (like prod) may only be moved by admins."
          />
          {tags.length === 0 ? (
            <EmptyState title="No tags defined" description="Assigning a tag to an entry also creates it here." />
          ) : (
            <Table>
              <thead>
                <tr>
                  <th>Tag</th>
                  <th>Protection</th>
                  <th>Position</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {tags.map((tag) => (
                  <tr key={tag.name}>
                    <td>
                      <Badge tone="accent">{tag.name}</Badge>
                      {tag.displayName ? (
                        <span className="ds-muted ds-small"> {tag.displayName}</span>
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
                      label="Tag"
                      value={tagName}
                      onChange={(event) => setTagName(event.target.value)}
                      placeholder="prod"
                    />
                    <TextField
                      label="Display name"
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
                    <span>Protected (admin-only moves)</span>
                  </label>
                  <Cluster>
                    <Button type="submit" variant="secondary" size="sm">
                      <PlusIcon size={15} />
                      Save tag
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
        description="Every entry, version, and tag in the project is removed. This cannot be undone."
        confirmLabel="Delete project"
        onConfirm={onDeleteProject}
        onCancel={() => setConfirmDelete(false)}
      />
    </Stack>
  );
}
