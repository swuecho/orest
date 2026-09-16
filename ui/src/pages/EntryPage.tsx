import { useEntryBreadcrumb } from '../components/Layout';
import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type {
  ProjectTag,
  RegistryActivity,
  RegistryComment,
  RegistryEntryDetail,
  RegistryVersion,
  RegistryVersionSummary,
} from '@api';
import {
  addEntryOwnerMutation,
  assignProjectRegistryTagMutation,
  createEntryCommentMutation,
  deleteEntryCommentMutation,
  deleteProjectRegistryEntryMutation,
  getProjectRegistryEntryOptions,
  getProjectRegistryEntryQueryKey,
  getProjectRegistryVersionOptions,
  listEntryActivityOptions,
  listEntryActivityQueryKey,
  listEntryCommentsOptions,
  listEntryCommentsQueryKey,
  listProjectRegistryEntriesQueryKey,
  listProjectRegistryVersionsOptions,
  listProjectRegistryVersionsQueryKey,
  listProjectTagsOptions,
  removeEntryOwnerMutation,
  resolveEntryCommentMutation,
  resolveProjectRegistryEntryOptions,
  saveProjectRegistryVersionMutation,
  starEntryMutation,
  unassignProjectRegistryTagMutation,
  unresolveEntryCommentMutation,
  unstarEntryMutation,
  unwatchEntryMutation,
  updateEntryCommentMutation,
  updateProjectRegistryEntryMutation,
  watchEntryMutation,
} from '@api/query';
import { apiErrorMessage } from '../api/errors';
import { asCommentId, asEntryId, asProjectId, asUserId, type CommentId } from '../api/ids';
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
import {
  FORMATS,
  type EntryFormat,
  type EntryStatus,
  type EntryVisibility,
} from '../api/vocab';
import { useUnsavedChanges } from '../hooks/useUnsavedChanges';

export function EntryPage() {
  const params = useParams();
  const projectId = asProjectId(params.project ?? '');
  const id = asEntryId(params.id ?? '');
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

  const queryClient = useQueryClient();

  const detailQuery = useQuery(
    getProjectRegistryEntryOptions({ path: { project: projectId, id } }),
  );
  const versionsQuery = useQuery(
    listProjectRegistryVersionsOptions({ path: { project: projectId, id } }),
  );
  const catalogueQuery = useQuery(listProjectTagsOptions({ path: { project: projectId } }));
  const commentsQuery = useQuery(
    listEntryCommentsOptions({ path: { project: projectId, id } }),
  );
  const activityQuery = useQuery(
    listEntryActivityOptions({ path: { project: projectId, id }, query: { limit: 25 } }),
  );

  const detail = detailQuery.data ?? null;
  useEntryBreadcrumb(detail?.entry.id ?? '', detail?.entry.name);
  const versions = versionsQuery.data?.versions ?? [];
  const catalogue = catalogueQuery.data?.tags ?? [];
  const comments = commentsQuery.data?.comments ?? [];
  const activity = activityQuery.data?.activity ?? [];
  const loading = detailQuery.isPending;
  const error = detailQuery.error ? apiErrorMessage(detailQuery.error) : null;

  const latestVersionNumber = detail?.latest?.number ?? null;
  const contentQuery = useQuery({
    ...getProjectRegistryVersionOptions({
      path: { project: projectId, id, number: latestVersionNumber ?? 0 },
    }),
    enabled: latestVersionNumber !== null,
  });

  const [content, setContent] = useState('');
  const [originalContent, setOriginalContent] = useState('');
  const [format, setFormat] = useState<EntryFormat>('text');
  const [latestNumber, setLatestNumber] = useState<number | null>(null);
  const [message, setMessage] = useState('');

  const [selectedNumber, setSelectedNumber] = useState<number | null>(null);
  const selectedQuery = useQuery({
    ...getProjectRegistryVersionOptions({
      path: { project: projectId, id, number: selectedNumber ?? 0 },
    }),
    enabled: selectedNumber !== null,
  });
  const selected = selectedQuery.data ?? null;

  const [tagInput, setTagInput] = useState('');
  const [versionInput, setVersionInput] = useState('');
  const [resolveTag, setResolveTag] = useState<string | null>(null);
  const resolvedQuery = useQuery({
    ...resolveProjectRegistryEntryOptions({
      path: { project: projectId, id },
      query: { tag: resolveTag ?? '' },
    }),
    enabled: resolveTag !== null,
  });
  const resolved =
    resolveTag !== null && resolvedQuery.data
      ? { tag: resolveTag, version: resolvedQuery.data }
      : null;

  const [description, setDescription] = useState('');
  const [visibility, setVisibility] = useState<EntryVisibility>('project');
  const [status, setStatus] = useState<EntryStatus>('active');
  const [originalMeta, setOriginalMeta] = useState<{
    description: string;
    visibility: EntryVisibility;
    status: EntryStatus;
  }>({
    description: '',
    visibility: 'project',
    status: 'active',
  });
  const [confirmDelete, setConfirmDelete] = useState(false);

  const [ownerInput, setOwnerInput] = useState('');
  const [commentBody, setCommentBody] = useState('');
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editBody, setEditBody] = useState('');
  const [replyParentId, setReplyParentId] = useState<CommentId | null>(null);
  const [replyBody, setReplyBody] = useState('');
  const [pendingDelete, setPendingDelete] = useState<RegistryComment | null>(null);

  // Seed the local drafts from loaded data once per entry, so a background refetch
  // cannot clobber an edit in progress. The content baseline follows the latest version.
  const seededEntry = useRef<string | null>(null);
  const seededVersion = useRef<number | null>(null);

  useEffect(() => {
    seededEntry.current = null;
    seededVersion.current = null;
  }, [id]);

  useEffect(() => {
    if (!detail || seededEntry.current === id) return;
    seededEntry.current = id;
    setDescription(detail.entry.description ?? '');
    setVisibility(detail.entry.visibility);
    setStatus(detail.entry.status);
    setOriginalMeta({
      description: detail.entry.description ?? '',
      visibility: detail.entry.visibility,
      status: detail.entry.status,
    });
  }, [detail, id]);

  useEffect(() => {
    const version = contentQuery.data;
    if (!version || seededVersion.current === version.number) return;
    seededVersion.current = version.number;
    setContent(version.content);
    setOriginalContent(version.content);
    setFormat(version.format);
    setLatestNumber(version.number);
  }, [contentQuery.data]);

  const invalidateDetail = () =>
    queryClient.invalidateQueries({
      queryKey: getProjectRegistryEntryQueryKey({ path: { project: projectId, id } }),
    });

  // A discussion change can move the comment count, the version, and the activity feed.
  const invalidateDiscussion = () =>
    Promise.all([
      invalidateDetail(),
      queryClient.invalidateQueries({
        queryKey: listEntryCommentsQueryKey({ path: { project: projectId, id } }),
      }),
      queryClient.invalidateQueries({
        queryKey: listEntryActivityQueryKey({
          path: { project: projectId, id },
          query: { limit: 25 },
        }),
      }),
    ]);

  const saveVersion = useMutation(saveProjectRegistryVersionMutation());
  const star = useMutation(starEntryMutation());
  const unstar = useMutation(unstarEntryMutation());
  const watch = useMutation(watchEntryMutation());
  const unwatch = useMutation(unwatchEntryMutation());
  const addOwner = useMutation(addEntryOwnerMutation());
  const removeOwner = useMutation(removeEntryOwnerMutation());
  const createComment = useMutation(createEntryCommentMutation());
  const createReply = useMutation(createEntryCommentMutation());
  const updateComment = useMutation(updateEntryCommentMutation());
  const deleteComment = useMutation(deleteEntryCommentMutation());
  const resolveComment = useMutation(resolveEntryCommentMutation());
  const unresolveComment = useMutation(unresolveEntryCommentMutation());
  const assignTag = useMutation(assignProjectRegistryTagMutation());
  const unassignTag = useMutation(unassignProjectRegistryTagMutation());
  const saveMetadata = useMutation(updateProjectRegistryEntryMutation());
  const deleteEntry = useMutation(deleteProjectRegistryEntryMutation());

  const saving = saveVersion.isPending;
  const savingDescription = saveMetadata.isPending;
  const creatingComment = createComment.isPending;
  const submittingReply = createReply.isPending;

  const metaChanged =
    description !== originalMeta.description ||
    visibility !== originalMeta.visibility ||
    status !== originalMeta.status;
  const { blocker, allow } = useUnsavedChanges(content !== originalContent || metaChanged);

  const protectedTags = new Set(catalogue.filter((tag) => tag.protected).map((tag) => tag.name));
  const commentTree = useMemo(() => buildCommentTree(comments), [comments]);

  function onSave(event: FormEvent) {
    event.preventDefault();
    saveVersion.mutate(
      {
        path: { project: projectId, id },
        body: { content, format, message: message || null, baseVersion: latestNumber },
      },
      {
        onSuccess: (data) => {
          toast.success(
            data.created
              ? `Saved version ${data.version}.`
              : 'No changes — the content matches the newest version.',
          );
          setMessage('');
          void invalidateDetail();
          void queryClient.invalidateQueries({
            queryKey: listProjectRegistryVersionsQueryKey({ path: { project: projectId, id } }),
          });
          void queryClient.invalidateQueries({
            queryKey: listEntryActivityQueryKey({
              path: { project: projectId, id },
              query: { limit: 25 },
            }),
          });
        },
        onError: (mutationError) =>
          toast.error(apiErrorMessage(mutationError), 'Could not save'),
      },
    );
  }

  function onToggleStar() {
    if (!detail) return;
    const mutation = detail.starred ? unstar : star;
    mutation.mutate(
      { path: { project: projectId, id } },
      {
        onSuccess: () => void invalidateDetail(),
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onToggleWatch() {
    if (!detail || currentUserId === null) return;
    const watching = detail.watchers.includes(currentUserId);
    const mutation = watching ? unwatch : watch;
    mutation.mutate(
      { path: { project: projectId, id } },
      {
        onSuccess: () => void invalidateDetail(),
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onAddOwner(event: FormEvent) {
    event.preventDefault();
    const userId = ownerInput.trim();
    if (!/^[0-9]+$/.test(userId) || Number(userId) < 1) {
      toast.error('Enter a numeric user id.');
      return;
    }
    addOwner.mutate(
      { path: { project: projectId, id, user: asUserId(userId) } },
      {
        onSuccess: () => {
          setOwnerInput('');
          void invalidateDetail();
          toast.success(`Added owner #${userId}.`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onRemoveOwner(userId: string) {
    removeOwner.mutate(
      { path: { project: projectId, id, user: asUserId(userId) } },
      {
        onSuccess: () => {
          void invalidateDetail();
          toast.success(`Removed owner #${userId}.`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onCreateComment(event: FormEvent) {
    event.preventDefault();
    if (!commentBody.trim()) return;
    createComment.mutate(
      {
        path: { project: projectId, id },
        body: { body: commentBody, version: latestNumber ?? null },
      },
      {
        onSuccess: () => {
          setCommentBody('');
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onStartReply(comment: RegistryComment) {
    setReplyParentId(asCommentId(comment.id));
    setReplyBody('');
  }

  function onCancelReply() {
    setReplyParentId(null);
    setReplyBody('');
  }

  function onSubmitReply(parentId: CommentId) {
    if (!replyBody.trim()) return;
    createReply.mutate(
      {
        path: { project: projectId, id },
        body: { body: replyBody, version: latestNumber ?? null, parentId },
      },
      {
        onSuccess: () => {
          setReplyParentId(null);
          setReplyBody('');
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onStartEdit(comment: RegistryComment) {
    setEditingId(comment.id);
    setEditBody(comment.body);
  }

  function onSaveComment(commentId: string) {
    updateComment.mutate(
      {
        path: { project: projectId, comment: asCommentId(commentId) },
        body: { body: editBody },
      },
      {
        onSuccess: () => {
          setEditingId(null);
          setEditBody('');
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onDeleteComment(commentId: string) {
    deleteComment.mutate(
      { path: { project: projectId, comment: asCommentId(commentId) } },
      {
        onSuccess: () => {
          toast.success('Comment deleted.');
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onConfirmDeleteComment() {
    if (!pendingDelete) return;
    const commentId = pendingDelete.id;
    setPendingDelete(null);
    onDeleteComment(commentId);
  }

  function onToggleResolve(comment: RegistryComment) {
    const mutation = comment.resolvedAt ? unresolveComment : resolveComment;
    mutation.mutate(
      { path: { project: projectId, comment: comment.id } },
      {
        onSuccess: () => void invalidateDiscussion(),
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onAssign(event: FormEvent) {
    event.preventDefault();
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
    assignTag.mutate(
      {
        path: { project: projectId, id, tag },
        body: { version },
      },
      {
        onSuccess: () => {
          setTagInput('');
          setVersionInput('');
          void invalidateDetail();
          toast.success(`Tagged ${tag} at v${version}.`);
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onUnassign(tag: string) {
    unassignTag.mutate(
      { path: { project: projectId, id, tag } },
      {
        onSuccess: () => {
          if (resolveTag === tag) setResolveTag(null);
          toast.success(`Removed tag ${tag}.`);
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onResolve(tag: string) {
    setResolveTag(tag);
  }

  function onViewVersion(number: number) {
    setSelectedNumber(number);
  }

  function onSaveMetadata(event: FormEvent) {
    event.preventDefault();
    saveMetadata.mutate(
      {
        path: { project: projectId, id },
        body: { description: description || null, visibility, status },
      },
      {
        onSuccess: () => {
          setOriginalMeta({ description: description || '', visibility, status });
          void invalidateDetail();
          toast.success('Details saved.');
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onDelete() {
    setConfirmDelete(false);
    deleteEntry.mutate(
      { path: { project: projectId, id } },
      {
        onSuccess: () => {
          allow();
          void queryClient.invalidateQueries({
            queryKey: listProjectRegistryEntriesQueryKey({ path: { project: projectId } }),
          });
          navigate(`/projects/${projectId}/entries`, { replace: true });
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

  if (!detail) {
    return (
      <Stack gap={4}>
        <Alert tone="danger">{error ?? 'Entry not found.'}</Alert>
        <Link className="ds-button ds-button--secondary ds-button--md" to={`/projects/${projectId}/entries`}>Back to entries</Link>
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
                        onChange={(event) => setFormat(event.target.value as EntryFormat)}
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
                  <Button variant="secondary" size="sm" onClick={() => setSelectedNumber(null)}>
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
                      onChange={(event) => setVisibility(event.target.value as EntryVisibility)}
                    >
                      <option value="project">Project</option>
                      <option value="private">Private</option>
                    </SelectField>
                    <SelectField
                      label="Status"
                      value={status}
                      onChange={(event) => setStatus(event.target.value as EntryStatus)}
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
