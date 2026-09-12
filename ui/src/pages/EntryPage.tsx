import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import {
  addEntryOwner,
  assignProjectRegistryTag,
  createEntryComment,
  deleteEntryComment,
  deleteProjectRegistryEntry,
  getProjectRegistryEntry,
  getProjectRegistryVersion,
  listEntryActivity,
  listEntryComments,
  listProjectRegistryVersions,
  listProjectTags,
  removeEntryOwner,
  resolveEntryComment,
  resolveProjectRegistryEntry,
  saveProjectRegistryVersion,
  starEntry,
  unassignProjectRegistryTag,
  unresolveEntryComment,
  unstarEntry,
  unwatchEntry,
  updateEntryComment,
  updateProjectRegistryEntry,
  watchEntry,
  type ProjectTag,
  type RegistryActivity,
  type RegistryComment,
  type RegistryEntryDetail,
  type RegistryVersion,
  type RegistryVersionSummary,
} from '@api';
import { apiErrorMessage } from '../api/errors';
import { buildCommentTree, CommentThread, countDescendants } from '../components/Comments';
import { ContentView, EntryEditor } from '../components/editors';
import { InboxIcon, TagIcon, TrashIcon } from '../components/icons';
import { KindBadge } from '../components/KindBadge';
import { formatDateTime as formatDate } from '../lib/format';
import {
  Alert,
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  Divider,
  EmptyState,
  LinkButton,
  PageHeader,
  SelectField,
  Spinner,
  Stack,
  TextField,
  Textarea,
  cx,
  useToast,
} from '../design-system';
import { atLeast, canDeleteEntry, canEdit, canManageTags } from '../workspace/roles';
import { useWorkspace } from '../workspace/WorkspaceContext';
import { useProjectUserDirectory } from '../workspace/useUserDirectory';
import { FORMATS } from './EntriesPage';
import { useUnsavedChanges } from '../hooks/useUnsavedChanges';

export function EntryPage() {
  const params = useParams();
  const projectId = Number(params.project);
  const id = Number(params.id);
  const navigate = useNavigate();
  const { project: findProject, me } = useWorkspace();
  const currentUserId = me?.id ?? null;
  const role = findProject(projectId)?.role ?? null;
  const editable = canEdit(role);
  const deletable = canDeleteEntry(role);
  const manageTags = canManageTags(role);
  const isAdmin = atLeast(role, 'admin');
  const toast = useToast();
  const directory = useProjectUserDirectory(projectId);

  const [detail, setDetail] = useState<RegistryEntryDetail | null>(null);
  const [versions, setVersions] = useState<RegistryVersionSummary[]>([]);
  const [catalogue, setCatalogue] = useState<ProjectTag[]>([]);
  const [comments, setComments] = useState<RegistryComment[]>([]);
  const [activity, setActivity] = useState<RegistryActivity[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [content, setContent] = useState('');
  const [originalContent, setOriginalContent] = useState('');
  const [format, setFormat] = useState('text');
  const [latestNumber, setLatestNumber] = useState<number | null>(null);
  const [message, setMessage] = useState('');
  const [saving, setSaving] = useState(false);

  const [selected, setSelected] = useState<RegistryVersion | null>(null);

  const [tagInput, setTagInput] = useState('');
  const [versionInput, setVersionInput] = useState('');
  const [resolved, setResolved] = useState<{ tag: string; version: RegistryVersion } | null>(null);

  const [description, setDescription] = useState('');
  const [visibility, setVisibility] = useState('project');
  const [status, setStatus] = useState('active');
  const [originalMeta, setOriginalMeta] = useState({
    description: '',
    visibility: 'project',
    status: 'active',
  });
  const [savingDescription, setSavingDescription] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [ownerInput, setOwnerInput] = useState('');
  const [commentBody, setCommentBody] = useState('');
  const [creatingComment, setCreatingComment] = useState(false);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [editBody, setEditBody] = useState('');
  const [replyParentId, setReplyParentId] = useState<number | null>(null);
  const [replyBody, setReplyBody] = useState('');
  const [submittingReply, setSubmittingReply] = useState(false);
  const [pendingDelete, setPendingDelete] = useState<RegistryComment | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const [detailResult, versionsResult, tagsResult, commentsResult, activityResult] =
      await Promise.all([
        getProjectRegistryEntry({ path: { project: projectId, id } }),
        listProjectRegistryVersions({ path: { project: projectId, id } }),
        listProjectTags({ path: { project: projectId } }),
        listEntryComments({ path: { project: projectId, id } }),
        listEntryActivity({ path: { project: projectId, id }, query: { limit: 25 } }),
      ]);
    if (!detailResult.data) {
      setError(apiErrorMessage(detailResult.error));
      setLoading(false);
      return;
    }
    setDetail(detailResult.data);
    setDescription(detailResult.data.entry.description ?? '');
    setVisibility(detailResult.data.entry.visibility);
    setStatus(detailResult.data.entry.status);
    setOriginalMeta({
      description: detailResult.data.entry.description ?? '',
      visibility: detailResult.data.entry.visibility,
      status: detailResult.data.entry.status,
    });
    setVersions(versionsResult.data?.versions ?? []);
    setCatalogue(tagsResult.data?.tags ?? []);
    setComments(commentsResult.data?.comments ?? []);
    setActivity(activityResult.data?.activity ?? []);
    if (detailResult.data.latest) {
      const contentResult = await getProjectRegistryVersion({
        path: { project: projectId, id, number: detailResult.data.latest.number },
      });
      if (contentResult.data) {
        setContent(contentResult.data.content);
        setOriginalContent(contentResult.data.content);
        setFormat(contentResult.data.format);
        setLatestNumber(contentResult.data.number);
      }
    }
    setLoading(false);
  }, [projectId, id]);

  useEffect(() => {
    void load();
  }, [load]);

  const metaChanged =
    description !== originalMeta.description ||
    visibility !== originalMeta.visibility ||
    status !== originalMeta.status;
  const { blocker, allow } = useUnsavedChanges(content !== originalContent || metaChanged);

  const protectedTags = new Set(catalogue.filter((tag) => tag.protected).map((tag) => tag.name));
  const commentTree = useMemo(() => buildCommentTree(comments), [comments]);

  async function reloadDiscussion() {
    const [detailResult, commentsResult, activityResult] = await Promise.all([
      getProjectRegistryEntry({ path: { project: projectId, id } }),
      listEntryComments({ path: { project: projectId, id } }),
      listEntryActivity({ path: { project: projectId, id }, query: { limit: 25 } }),
    ]);
    if (detailResult.data) setDetail(detailResult.data);
    setComments(commentsResult.data?.comments ?? []);
    setActivity(activityResult.data?.activity ?? []);
  }

  async function onSave(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    const result = await saveProjectRegistryVersion({
      path: { project: projectId, id },
      body: { content, format, message: message || null, baseVersion: latestNumber },
    });
    setSaving(false);
    if (!result.data) {
      toast.error(apiErrorMessage(result.error), 'Could not save');
      return;
    }
    toast.success(
      result.data.created
        ? `Saved version ${result.data.version}.`
        : 'No changes — the content matches the newest version.',
    );
    setMessage('');
    await load();
  }

  async function onToggleStar() {
    if (!detail) return;
    const result = detail.starred
      ? await unstarEntry({ path: { project: projectId, id } })
      : await starEntry({ path: { project: projectId, id } });
    if (result.data) setDetail(result.data);
    else toast.error(apiErrorMessage(result.error));
  }

  async function onToggleWatch() {
    if (!detail || currentUserId === null) return;
    const watching = detail.watchers.includes(currentUserId);
    const result = watching
      ? await unwatchEntry({ path: { project: projectId, id } })
      : await watchEntry({ path: { project: projectId, id } });
    if (result.data) setDetail(result.data);
    else toast.error(apiErrorMessage(result.error));
  }

  async function onAddOwner(event: FormEvent) {
    event.preventDefault();
    const userId = Number(ownerInput);
    if (!Number.isInteger(userId) || userId < 1) {
      toast.error('Enter a numeric user id.');
      return;
    }
    const result = await addEntryOwner({ path: { project: projectId, id, user: userId } });
    if (result.data) {
      setDetail(result.data);
      setOwnerInput('');
      toast.success(`Added owner #${userId}.`);
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onRemoveOwner(userId: number) {
    const result = await removeEntryOwner({ path: { project: projectId, id, user: userId } });
    if (result.data) {
      setDetail(result.data);
      toast.success(`Removed owner #${userId}.`);
    } else toast.error(apiErrorMessage(result.error));
  }

  async function onCreateComment(event: FormEvent) {
    event.preventDefault();
    if (!commentBody.trim()) return;
    setCreatingComment(true);
    const result = await createEntryComment({
      path: { project: projectId, id },
      body: { body: commentBody, version: latestNumber ?? null },
    });
    setCreatingComment(false);
    if (!result.data) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    setCommentBody('');
    await reloadDiscussion();
  }

  function onStartReply(comment: RegistryComment) {
    setReplyParentId(comment.id);
    setReplyBody('');
  }

  function onCancelReply() {
    setReplyParentId(null);
    setReplyBody('');
  }

  async function onSubmitReply(parentId: number) {
    if (!replyBody.trim()) return;
    setSubmittingReply(true);
    const result = await createEntryComment({
      path: { project: projectId, id },
      body: { body: replyBody, version: latestNumber ?? null, parentId },
    });
    setSubmittingReply(false);
    if (!result.data) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    setReplyParentId(null);
    setReplyBody('');
    await reloadDiscussion();
  }

  function onStartEdit(comment: RegistryComment) {
    setEditingId(comment.id);
    setEditBody(comment.body);
  }

  async function onSaveComment(commentId: number) {
    const result = await updateEntryComment({
      path: { project: projectId, comment: commentId },
      body: { body: editBody },
    });
    if (!result.data) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    setEditingId(null);
    setEditBody('');
    await reloadDiscussion();
  }

  async function onDeleteComment(commentId: number) {
    const result = await deleteEntryComment({ path: { project: projectId, comment: commentId } });
    if (result.error) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    toast.success('Comment deleted.');
    await reloadDiscussion();
  }

  async function onConfirmDeleteComment() {
    if (!pendingDelete) return;
    const commentId = pendingDelete.id;
    setPendingDelete(null);
    await onDeleteComment(commentId);
  }

  async function onToggleResolve(comment: RegistryComment) {
    const result = comment.resolvedAt
      ? await unresolveEntryComment({ path: { project: projectId, comment: comment.id } })
      : await resolveEntryComment({ path: { project: projectId, comment: comment.id } });
    if (!result.data) {
      toast.error(apiErrorMessage(result.error));
      return;
    }
    await reloadDiscussion();
  }

  async function onAssign(event: FormEvent) {
    event.preventDefault();
    setError(null);
    const tag = tagInput.trim();
    const version = Number(versionInput);
    if (!tag || !Number.isInteger(version) || version < 1) {
      toast.error('Enter a tag and a version number of 1 or greater.');
      return;
    }
    if (protectedTags.has(tag) && !manageTags) {
      toast.error(`"${tag}" is a protected tag; an admin must move it.`);
      return;
    }
    const result = await assignProjectRegistryTag({
      path: { project: projectId, id, tag },
      body: { version },
    });
    if (result.data) {
      setTagInput('');
      setVersionInput('');
      setDetail(result.data);
      toast.success(`Tagged ${tag} at v${version}.`);
    } else {
      toast.error(apiErrorMessage(result.error));
    }
  }

  async function onUnassign(tag: string) {
    const result = await unassignProjectRegistryTag({ path: { project: projectId, id, tag } });
    if (result.data) {
      if (resolved?.tag === tag) setResolved(null);
      setDetail(result.data);
      toast.success(`Removed tag ${tag}.`);
      await reloadDiscussion();
    } else {
      toast.error(apiErrorMessage(result.error));
    }
  }

  async function onResolve(tag: string) {
    setError(null);
    const result = await resolveProjectRegistryEntry({
      path: { project: projectId, id },
      query: { tag },
    });
    if (result.data) setResolved({ tag, version: result.data });
    else toast.error(apiErrorMessage(result.error));
  }

  async function onViewVersion(number: number) {
    const result = await getProjectRegistryVersion({
      path: { project: projectId, id, number },
    });
    if (result.data) setSelected(result.data);
    else toast.error(apiErrorMessage(result.error));
  }

  async function onSaveMetadata(event: FormEvent) {
    event.preventDefault();
    setSavingDescription(true);
    const result = await updateProjectRegistryEntry({
      path: { project: projectId, id },
      body: { description: description || null, visibility, status },
    });
    setSavingDescription(false);
    if (result.data) {
      setDetail((current) => (current ? { ...current, entry: result.data! } : current));
      setOriginalMeta({ description: description || '', visibility, status });
      toast.success('Details saved.');
    } else {
      toast.error(apiErrorMessage(result.error));
    }
  }

  async function onDelete() {
    setConfirmDelete(false);
    const result = await deleteProjectRegistryEntry({ path: { project: projectId, id } });
    if (result.error) toast.error(apiErrorMessage(result.error));
    else {
      allow();
      navigate(`/projects/${projectId}/entries`, { replace: true });
    }
  }

  if (loading) {
    return (
      <div className="app-centered">
        <Spinner />
      </div>
    );
  }

  if (!detail) {
    return (
      <Stack gap={4}>
        <Alert tone="danger">{error ?? 'Entry not found.'}</Alert>
        <Link to={`/projects/${projectId}/entries`}>Back to entries</Link>
      </Stack>
    );
  }

  const entry = detail.entry;
  const changed = content !== originalContent;
  const watching = currentUserId !== null && detail.watchers.includes(currentUserId);
  const pendingDeleteReplies = pendingDelete ? countDescendants(comments, pendingDelete.id) : 0;

  return (
    <Stack gap={6}>
      <PageHeader
        breadcrumb={
          <>
            <Link to={`/projects/${projectId}/entries`}>Entries</Link>
            <span className="ds-subtle">/</span>
            <KindBadge kind={entry.kind} />
          </>
        }
        title={entry.name}
        description={entry.description ?? undefined}
        actions={
          <Cluster gap={2}>
            <Button variant="secondary" size="sm" onClick={() => void onToggleStar()}>
              {detail.starred ? '★ Starred' : '☆ Star'}
            </Button>
            <Button variant="secondary" size="sm" onClick={() => void onToggleWatch()}>
              {watching ? 'Watching' : 'Watch'}
            </Button>
            {deletable ? (
              <Button variant="danger-ghost" size="sm" onClick={() => setConfirmDelete(true)}>
                <TrashIcon size={15} />
                Delete
              </Button>
            ) : null}
          </Cluster>
        }
      />

      {error ? <Alert tone="danger">{error}</Alert> : null}

      <div className="entry-layout">
        <Stack gap={5}>
          <Card>
            <CardHeader
              title="Content"
              description="Saving different content appends a version; identical content does not."
              actions={
                <Cluster gap={2}>
                  {latestNumber !== null ? <Badge tone="neutral">Latest v{latestNumber}</Badge> : null}
                  {entry.status === 'archived' ? <Badge tone="warning">Archived</Badge> : null}
                  {changed ? <Badge tone="warning">Unsaved</Badge> : null}
                </Cluster>
              }
            />
            <CardBody>
              {editable ? (
                <form onSubmit={onSave}>
                  <Stack gap={4}>
                    <Cluster gap={3} align="flex-end">
                      <SelectField
                        label="Format"
                        className="app-field-sm"
                        value={format}
                        onChange={(event) => setFormat(event.target.value)}
                      >
                        {FORMATS.map((option) => (
                          <option key={option} value={option}>
                            {option}
                          </option>
                        ))}
                      </SelectField>
                      <TextField
                        label="Change note"
                        className="entry-grow"
                        value={message}
                        onChange={(event) => setMessage(event.target.value)}
                        placeholder="Why did this change?"
                      />
                    </Cluster>
                    <div className="ds-field">
                      <span className="ds-field__label">Content</span>
                      <EntryEditor
                        value={content}
                        onChange={setContent}
                        format={format}
                        minHeight="20rem"
                      />
                    </div>
                    <Cluster justify="space-between">
                      <Button type="submit" loading={saving}>
                        Save new version
                      </Button>
                      <span className="ds-muted ds-small">
                        Uses v{latestNumber ?? 0} as the base for conflict detection.
                      </span>
                    </Cluster>
                  </Stack>
                </form>
              ) : (
                <Stack gap={3}>
                  <ContentView content={content} format={format} />
                  <span className="ds-muted ds-small">
                    You have view-only access to this project.
                  </span>
                </Stack>
              )}
            </CardBody>
          </Card>

          <Card>
            <CardHeader
              title="Versions"
              description={`${versions.length} version${versions.length === 1 ? '' : 's'}`}
            />
            {versions.length === 0 ? (
              <EmptyState icon={<InboxIcon size={20} />} title="No versions" />
            ) : (
              <div className="version-list">
                {versions.map((version) => (
                  <div
                    key={version.number}
                    className={cx(
                      'version-row',
                      selected?.number === version.number && 'version-row--selected',
                    )}
                  >
                    <LinkButton onClick={() => onViewVersion(version.number)}>
                      v{version.number}
                    </LinkButton>
                    <span className="ds-muted ds-small">{formatDate(version.createdAt)}</span>
                    <span className="ds-muted ds-small">{directory.name(version.authorId)}</span>
                    <span className="ds-muted ds-mono ds-small">
                      {version.contentHash.slice(0, 10)}
                    </span>
                    <span className="ds-truncate">{version.message ?? '—'}</span>
                  </div>
                ))}
              </div>
            )}
            {selected ? (
              <div className="version-preview">
                <Cluster justify="space-between" style={{ marginBottom: 'var(--space-3)' }}>
                  <Cluster gap={2}>
                    <strong>v{selected.number}</strong>
                    <span className="ds-muted ds-small ds-mono">
                      {selected.contentHash.slice(0, 12)}
                    </span>
                  </Cluster>
                  <Button variant="secondary" size="sm" onClick={() => setSelected(null)}>
                    Close
                  </Button>
                </Cluster>
                <ContentView content={selected.content} format={selected.format} />
              </div>
            ) : null}
          </Card>

          <Card>
            <CardHeader
              title="Discussion"
              description={`${detail.commentCount} comment${detail.commentCount === 1 ? '' : 's'}`}
            />
            <CardBody>
              {comments.length === 0 ? (
                <p className="ds-muted ds-small">No comments yet.</p>
              ) : (
                <CommentThread
                  nodes={commentTree}
                  actions={{
                    editable,
                    currentUserId,
                    isAdmin,
                    editingId,
                    editBody,
                    setEditBody,
                    onStartEdit,
                    onCancelEdit: () => setEditingId(null),
                    onSaveEdit: (commentId) => void onSaveComment(commentId),
                    onDelete: (comment) => setPendingDelete(comment),
                    onToggleResolve: (comment) => void onToggleResolve(comment),
                    authorName: directory.name,
                    authorImage: directory.image,
                    replyParentId,
                    replyBody,
                    setReplyBody,
                    onStartReply,
                    onCancelReply,
                    onSubmitReply: (parentId) => void onSubmitReply(parentId),
                    submittingReply,
                    formatDate,
                  }}
                />
              )}

              {editable ? (
                <form onSubmit={onCreateComment} className="comment-composer">
                  <Textarea
                    value={commentBody}
                    onChange={(event) => setCommentBody(event.target.value)}
                    placeholder="Add a comment…"
                  />
                  <Cluster justify="flex-end">
                    <Button type="submit" size="sm" loading={creatingComment} disabled={!commentBody.trim()}>
                      Comment
                    </Button>
                  </Cluster>
                </form>
              ) : null}
            </CardBody>
          </Card>

          <Card>
            <CardHeader title="Activity" description="Newest first." />
            <CardBody>
              {activity.length === 0 ? (
                <p className="ds-muted ds-small">No activity yet.</p>
              ) : (
                <ul className="activity-list">
                  {activity.map((event) => (
                    <li key={event.id} className="activity-item">
                      <span className="activity-item__dot" aria-hidden />
                      <div className="activity-item__body">
                        <div className="activity-item__summary">{event.summary}</div>
                        <div className="ds-muted ds-small">
                          <span className="activity-item__verb">{event.verb}</span>
                          {event.actorId != null ? ` · ${directory.name(event.actorId)}` : ''} ·{' '}
                          {formatDate(event.createdAt)}
                        </div>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>
        </Stack>

        <aside className="entry-sidebar">
          <Card>
            <CardHeader title="Details" />
            <CardBody>
              {editable ? (
                <form onSubmit={onSaveMetadata}>
                  <Stack gap={3}>
                    <TextField
                      label="Description"
                      value={description}
                      onChange={(event) => setDescription(event.target.value)}
                      placeholder="Optional"
                    />
                    <SelectField
                      label="Visibility"
                      value={visibility}
                      onChange={(event) => setVisibility(event.target.value)}
                    >
                      <option value="project">Project</option>
                      <option value="private">Private</option>
                    </SelectField>
                    <SelectField
                      label="Status"
                      value={status}
                      onChange={(event) => setStatus(event.target.value)}
                    >
                      <option value="active">Active</option>
                      <option value="archived">Archived</option>
                    </SelectField>
                    <Button type="submit" variant="secondary" size="sm" loading={savingDescription}>
                      Save details
                    </Button>
                  </Stack>
                </form>
              ) : null}
              <Divider />
              <dl className="app-meta">
                <div>
                  <dt>Kind</dt>
                  <dd>
                    <KindBadge kind={entry.kind} />
                  </dd>
                </div>
                <div>
                  <dt>Visibility</dt>
                  <dd className="ds-muted">{entry.visibility}</dd>
                </div>
                <div>
                  <dt>Status</dt>
                  <dd className="ds-muted">{entry.status}</dd>
                </div>
                <div>
                  <dt>Owners</dt>
                  <dd>
                    {detail.owners.length === 0 ? (
                      <span className="ds-muted ds-small">None</span>
                    ) : (
                      <Cluster gap={2}>
                        {detail.owners.map((ownerId) => (
                          <span key={ownerId} className="person-chip">
                            {directory.name(ownerId)}
                            {editable ? (
                              <button
                                type="button"
                                className="person-chip__remove"
                                aria-label={`Remove owner ${ownerId}`}
                                onClick={() => void onRemoveOwner(ownerId)}
                              >
                                ×
                              </button>
                            ) : null}
                          </span>
                        ))}
                      </Cluster>
                    )}
                  </dd>
                </div>
                <div>
                  <dt>Watchers</dt>
                  <dd>
                    {detail.watchers.length === 0 ? (
                      <span className="ds-muted ds-small">None</span>
                    ) : (
                      <Cluster gap={2}>
                        {detail.watchers.map((watcherId) => (
                          <span key={watcherId} className="person-chip">
                            {directory.name(watcherId)}
                          </span>
                        ))}
                      </Cluster>
                    )}
                  </dd>
                </div>
                <div>
                  <dt>Created</dt>
                  <dd className="ds-muted">{formatDate(entry.createdAt)}</dd>
                </div>
              </dl>
              {editable ? (
                <form onSubmit={onAddOwner} className="owner-add">
                  <TextField
                    label="Add owner by user id"
                    value={ownerInput}
                    onChange={(event) => setOwnerInput(event.target.value)}
                    placeholder="42"
                  />
                  <Button type="submit" variant="secondary" size="sm">
                    Add owner
                  </Button>
                </form>
              ) : null}
            </CardBody>
          </Card>

          <Card>
            <CardHeader title="Tags" description="Point a free-form label at a version." />
            <CardBody>
              {detail.tags.length === 0 ? (
                <p className="ds-muted ds-small">No tags yet.</p>
              ) : (
                <ul className="tag-list">
                  {detail.tags.map((assignment) => (
                    <li key={assignment.tag} className="tag-list__item">
                      <Badge tone="accent">{assignment.tag}</Badge>
                      {protectedTags.has(assignment.tag) ? (
                        <Badge tone="warning">protected</Badge>
                      ) : null}
                      <span className="ds-muted ds-small">v{assignment.version}</span>
                      <div className="tag-list__actions">
                        <Button variant="ghost" size="sm" onClick={() => onResolve(assignment.tag)}>
                          Resolve
                        </Button>
                        {editable && (manageTags || !protectedTags.has(assignment.tag)) ? (
                          <Button
                            variant="danger-ghost"
                            size="sm"
                            onClick={() => onUnassign(assignment.tag)}
                          >
                            Remove
                          </Button>
                        ) : null}
                      </div>
                    </li>
                  ))}
                </ul>
              )}

              {editable ? (
                <form onSubmit={onAssign}>
                  <Stack gap={3}>
                    <Cluster gap={3} align="flex-end">
                      <TextField
                        label="Tag"
                        className="entry-grow"
                        value={tagInput}
                        onChange={(event) => setTagInput(event.target.value)}
                        placeholder="prod"
                      />
                      <TextField
                        label="Version"
                        className="app-field-xs"
                        type="number"
                        min={1}
                        value={versionInput}
                        onChange={(event) => setVersionInput(event.target.value)}
                        placeholder="1"
                      />
                    </Cluster>
                    <Button type="submit" variant="secondary" size="sm">
                      <TagIcon size={15} />
                      Assign tag
                    </Button>
                  </Stack>
                </form>
              ) : null}

              {resolved ? (
                <div className="tag-resolved">
                  <Cluster gap={2}>
                    <Badge tone="accent">{resolved.tag}</Badge>
                    <span className="ds-muted ds-small">
                      resolves to v{resolved.version.number}
                    </span>
                  </Cluster>
                  <ContentView
                    content={resolved.version.content}
                    format={resolved.version.format}
                  />
                </div>
              ) : null}
            </CardBody>
          </Card>
        </aside>
      </div>

      <ConfirmDialog
        open={confirmDelete}
        tone="danger"
        title="Delete this entry?"
        description="The entry and its entire version history and tags are removed. This cannot be undone."
        confirmLabel="Delete entry"
        onConfirm={onDelete}
        onCancel={() => setConfirmDelete(false)}
      />

      <ConfirmDialog
        open={pendingDelete !== null}
        tone="danger"
        title="Delete this comment?"
        description={
          pendingDeleteReplies > 0
            ? `This comment and its ${pendingDeleteReplies} ${
                pendingDeleteReplies === 1 ? 'reply' : 'replies'
              } are removed. This cannot be undone.`
            : 'This comment is removed. This cannot be undone.'
        }
        confirmLabel="Delete comment"
        onConfirm={() => void onConfirmDeleteComment()}
        onCancel={() => setPendingDelete(null)}
      />

      <ConfirmDialog
        open={blocker.state === 'blocked'}
        tone="danger"
        title="Discard unsaved changes?"
        description="This entry has edits that have not been saved. Leaving now will lose them."
        confirmLabel="Discard changes"
        cancelLabel="Keep editing"
        onConfirm={() => blocker.proceed?.()}
        onCancel={() => blocker.reset?.()}
      />
    </Stack>
  );
}
