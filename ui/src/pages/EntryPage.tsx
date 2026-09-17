import { useEntryBreadcrumb } from '../components/Layout';
import { Fragment, useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type {
  ProjectTag,
  RegistryActivity,
  RegistryComment,
  RegistryEntryDetail,
  RegistryTagAssignment,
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
import { VersionDiff } from '../components/VersionDiff';
import { ActivityIcon, InboxIcon, PlusIcon, SettingsIcon, TrashIcon } from '../components/icons';
import { KindBadge } from '../components/KindBadge';
import { formatDateTime as formatDate, formatRelative } from '../lib/format';
import {
  Alert,
  Badge,
  Button,
  Card,
  CardBody,
  CardHeader,
  Cluster,
  ConfirmDialog,
  Dialog,
  Divider,
  EmptyState,
  LinkButton,
  PageHeader,
  SegmentedControl,
  Select,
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

/** A failed query with the one recovery a user needs: try again. */
function RetryAlert({ error, onRetry }: { error: unknown; onRetry: () => void }) {
  return (
    <Alert tone="danger">
      {apiErrorMessage(error)}{' '}
      <Button size="sm" variant="secondary" onClick={onRetry}>
        Retry
      </Button>
    </Alert>
  );
}

/** One resolve URL and its copy action, for a consumer to paste as-is. */
function ResolveSnippet({ label, url }: { label: string; url: string }) {
  const toast = useToast();
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      toast.success(`Copied the ${label} URL.`);
    } catch {
      toast.error('Could not copy to the clipboard.');
    }
  }
  return (
    <div className="consume-row">
      <Badge tone="accent">{label}</Badge>
      <code className="consume-row__url">{url}</code>
      <Button size="sm" variant="secondary" onClick={() => void copy()}>
        Copy
      </Button>
    </div>
  );
}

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
  const [previewMode, setPreviewMode] = useState<'content' | 'diff'>('content');
  const selectedQuery = useQuery({
    ...getProjectRegistryVersionOptions({
      path: { project: projectId, id, number: selectedNumber ?? 0 },
    }),
    enabled: selectedNumber !== null,
  });
  const selected = selectedQuery.data ?? null;
  const previousNumber =
    selectedNumber !== null && selectedNumber > 1 ? selectedNumber - 1 : null;
  const previousQuery = useQuery({
    ...getProjectRegistryVersionOptions({
      path: { project: projectId, id, number: previousNumber ?? 0 },
    }),
    enabled: previousNumber !== null && previewMode === 'diff',
  });

  const [tagInput, setTagInput] = useState('');
  const [taggingVersion, setTaggingVersion] = useState<number | null>(null);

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
  const [detailsOpen, setDetailsOpen] = useState(false);
  const [activityOpen, setActivityOpen] = useState(false);
  const [noteOpen, setNoteOpen] = useState(false);
  const [consumeOpen, setConsumeOpen] = useState(false);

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

  // A page-level failure can come from any card; retry them together.
  function retryAll() {
    void Promise.all([
      detailQuery.refetch(),
      versionsQuery.refetch(),
      catalogueQuery.refetch(),
      commentsQuery.refetch(),
      activityQuery.refetch(),
    ]);
  }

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

  const descriptionChanged = description !== originalMeta.description;
  const detailsChanged =
    visibility !== originalMeta.visibility || status !== originalMeta.status;
  const changed = content !== originalContent;
  // The description auto-saves, so only content and visibility/status block navigation.
  const { blocker, allow } = useUnsavedChanges(changed || detailsChanged);

  const protectedTags = new Set(catalogue.filter((tag) => tag.protected).map((tag) => tag.name));
  const commentTree = useMemo(() => buildCommentTree(comments), [comments]);

  // A tag points at exactly one version, so reassigning it moves it. Surface that.
  const tagMovesFrom =
    taggingVersion !== null && tagInput.trim() !== ''
      ? detail?.tags.find(
          (assignment) =>
            assignment.tag === tagInput.trim() && assignment.version !== taggingVersion,
        )?.version ?? null
      : null;

  // Tags point at a version, so the merged history shows each one on its version row.
  const tagsByVersion = useMemo(() => {
    const byVersion = new Map<number, RegistryTagAssignment[]>();
    for (const assignment of detail?.tags ?? []) {
      const existing = byVersion.get(assignment.version);
      if (existing) existing.push(assignment);
      else byVersion.set(assignment.version, [assignment]);
    }
    return byVersion;
  }, [detail]);

  // Cmd/Ctrl+S saves. The latest-ref pattern keeps one listener registered while it
  // always sees the current content and dirty state.
  const saveRef = useRef<() => void>(() => {});
  useEffect(() => {
    saveRef.current = () => {
      if (editable && changed && !saving) setNoteOpen(true);
    };
  });
  useEffect(() => {
    function onKeyDown(event: KeyboardEvent) {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') {
        event.preventDefault();
        saveRef.current();
      }
    }
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, []);

  function saveContent() {
    saveVersion.mutate(
      {
        path: { project: projectId, id },
        body: { content, format, message: message || null, baseVersion: latestNumber },
      },
      {
        onSuccess: (data) => {
          setNoteOpen(false);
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

  function onSave(event: FormEvent) {
    event.preventDefault();
    if (changed && !saving) setNoteOpen(true);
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
    const userId = directory.resolve(ownerInput);
    if (!userId) {
      toast.error('Enter the email of a project member.');
      return;
    }
    addOwner.mutate(
      { path: { project: projectId, id, user: asUserId(userId) } },
      {
        onSuccess: () => {
          setOwnerInput('');
          void invalidateDetail();
          toast.success(`Added ${directory.name(userId)} as an owner.`);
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

  function openTagForm(version: number) {
    setTaggingVersion(version);
    setTagInput('');
  }

  function cancelTagForm() {
    setTaggingVersion(null);
    setTagInput('');
  }

  function onAssignTag(event: FormEvent) {
    event.preventDefault();
    if (taggingVersion === null) return;
    const tag = tagInput.trim();
    if (!tag) {
      toast.error('Enter a tag.');
      return;
    }
    if (protectedTags.has(tag) && !manageTags) {
      toast.error(`"${tag}" is a protected tag; an admin must move it.`);
      return;
    }
    assignTag.mutate(
      {
        path: { project: projectId, id, tag },
        body: { version: taggingVersion },
      },
      {
        onSuccess: () => {
          toast.success(`Tagged ${tag} at v${taggingVersion}.`);
          cancelTagForm();
          void invalidateDetail();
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
          toast.success(`Removed tag ${tag}.`);
          void invalidateDiscussion();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onViewVersion(number: number) {
    setSelectedNumber(number);
    setPreviewMode('content');
  }

  function onLoadVersion(version: RegistryVersion) {
    setContent(version.content);
    setFormat(version.format);
    setSelectedNumber(null);
    toast.success(`Loaded v${version.number} into the editor. Save to create a new version.`);
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  async function onCopyVersion(version: RegistryVersion) {
    try {
      await navigator.clipboard.writeText(version.content);
      toast.success(`Copied v${version.number}.`);
    } catch {
      toast.error('Could not copy to the clipboard.');
    }
  }

  const apiBase = import.meta.env.VITE_API_BASE_URL || window.location.origin;
  function resolveUrl(tag?: string) {
    const query = tag ? `?tag=${encodeURIComponent(tag)}` : '';
    return `${apiBase}/api/projects/${projectId}/entries/${id}/resolve${query}`;
  }

  function saveDescription() {
    if (!editable || !descriptionChanged || savingDescription) return;
    saveMetadata.mutate(
      {
        path: { project: projectId, id },
        // The update replaces every metadata field, so keep visibility/status as saved.
        body: {
          description: description || null,
          visibility: originalMeta.visibility,
          status: originalMeta.status,
        },
      },
      {
        onSuccess: () => {
          setOriginalMeta((previous) => ({ ...previous, description: description || '' }));
          void invalidateDetail();
        },
        onError: (mutationError) => toast.error(apiErrorMessage(mutationError)),
      },
    );
  }

  function onSaveDetails(event: FormEvent) {
    event.preventDefault();
    saveMetadata.mutate(
      {
        path: { project: projectId, id },
        // Send the saved description, not an in-flight draft: this form only owns
        // visibility and status, and the update replaces every field.
        body: { description: originalMeta.description || null, visibility, status },
      },
      {
        onSuccess: () => {
          setOriginalMeta((previous) => ({ ...previous, visibility, status }));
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
        {detailQuery.error ? (
          <RetryAlert error={detailQuery.error} onRetry={() => void detailQuery.refetch()} />
        ) : (
          <Alert tone="danger">Entry not found.</Alert>
        )}
        <Link className="ds-button ds-button--secondary ds-button--md" to={`/projects/${projectId}/entries`}>Back to entries</Link>
      </Stack>
    );
  }

  const entry = detail.entry;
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
            <Button
              variant="secondary"
              size="sm"
              onClick={() => setDetailsOpen(true)}
            >
              <SettingsIcon size={15} />
              Details
            </Button>
            <Button
              variant="secondary"
              size="sm"
              onClick={() => setActivityOpen(true)}
            >
              <ActivityIcon size={15} />
              Activity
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

      {detailQuery.error ? (
        <RetryAlert error={detailQuery.error} onRetry={retryAll} />
      ) : null}

      <div className="entry-layout">
        <Stack gap={5}>
          <Card>
            <CardHeader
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
                <>
                  <form
                    className="entry-description-form"
                    onSubmit={(event) => {
                      event.preventDefault();
                      saveDescription();
                    }}
                  >
                    <TextField
                      label="Description"
                      className="entry-grow"
                      value={description}
                      onChange={(event) => setDescription(event.target.value)}
                      onBlur={saveDescription}
                      placeholder="Optional"
                    />
                    {savingDescription ? (
                      <span className="ds-muted ds-small">Saving…</span>
                    ) : null}
                  </form>
                  <Divider />
                  <form onSubmit={onSave}>
                    <Stack gap={4}>
                      <div className="ds-field">
                        <div className="entry-content-head">
                          <span className="ds-field__label">Content</span>
                          <Select
                            aria-label="Content format"
                            className="app-field-sm"
                            value={format}
                            onChange={(event) => setFormat(event.target.value as EntryFormat)}
                          >
                            {FORMATS.map((option) => (
                              <option key={option} value={option}>
                                {option}
                              </option>
                            ))}
                          </Select>
                        </div>
                        <EntryEditor
                          value={content}
                          onChange={setContent}
                          format={format}
                          minHeight="20rem"
                        />
                      </div>
                      <Cluster justify="space-between">
                        <Button type="submit" loading={saving} disabled={!changed}>
                          Save new version
                        </Button>
                        <span className="ds-muted ds-small">
                          {changed ? 'Saving appends a new version.' : 'No unsaved changes.'}
                        </span>
                      </Cluster>
                    </Stack>
                  </form>
                </>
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
              title="Versions & tags"
              description={`${versions.length} version${versions.length === 1 ? '' : 's'} · ${detail.tags.length} tag${detail.tags.length === 1 ? '' : 's'}`}
              actions={
                <Button variant="secondary" size="sm" onClick={() => setConsumeOpen(true)}>
                  API
                </Button>
              }
            />
            <datalist id="tag-catalogue">
              {catalogue
                .filter((tag) => manageTags || !tag.protected)
                .map((tag) => (
                  <option key={tag.name} value={tag.name} />
                ))}
            </datalist>
            {versionsQuery.isError ? (
              <CardBody>
                <RetryAlert
                  error={versionsQuery.error}
                  onRetry={() => void versionsQuery.refetch()}
                />
              </CardBody>
            ) : versions.length === 0 ? (
              <EmptyState icon={<InboxIcon size={20} />} title="No versions" />
            ) : (
              <div className="version-list">
                {versions.map((version) => (
                  <Fragment key={version.number}>
                    <div
                      className={cx(
                        'version-row',
                        selected?.number === version.number && 'version-row--selected',
                      )}
                    >
                      {version.number === latestNumber ? (
                        <Badge tone="neutral">latest</Badge>
                      ) : (
                        <span aria-hidden />
                      )}
                      <LinkButton onClick={() => onViewVersion(version.number)}>
                        v{version.number}
                      </LinkButton>
                      <time
                        className="ds-muted ds-small"
                        dateTime={version.createdAt}
                        title={formatDate(version.createdAt)}
                      >
                        {formatRelative(version.createdAt)}
                      </time>
                      <span className="ds-muted ds-small">{directory.name(version.authorId)}</span>
                      <span className="ds-muted ds-mono ds-small">
                        {version.contentHash.slice(0, 10)}
                      </span>
                      <span className="ds-truncate">{version.message ?? '—'}</span>
                      <div className="version-row__tags">
                        {(tagsByVersion.get(version.number) ?? []).map((assignment) => (
                          <span key={assignment.tag} className="version-tag">
                            <Badge tone="accent">{assignment.tag}</Badge>
                            {protectedTags.has(assignment.tag) ? (
                              <Badge tone="warning">protected</Badge>
                            ) : null}
                            {editable && (manageTags || !protectedTags.has(assignment.tag)) ? (
                              <button
                                type="button"
                                className="version-tag__remove"
                                aria-label={`Remove tag ${assignment.tag}`}
                                title={`Remove ${assignment.tag}`}
                                onClick={() => void onUnassign(assignment.tag)}
                              >
                                ×
                              </button>
                            ) : null}
                          </span>
                        ))}
                        {editable && taggingVersion !== version.number ? (
                          <button
                            type="button"
                            className="version-tag-add"
                            onClick={() => openTagForm(version.number)}
                          >
                            <PlusIcon size={12} />
                            Tag
                          </button>
                        ) : null}
                      </div>
                    </div>
                    {taggingVersion === version.number ? (
                      <form className="version-tag-form" onSubmit={onAssignTag}>
                        <TextField
                          label={`Assign a tag to v${version.number}`}
                          className="entry-grow"
                          value={tagInput}
                          onChange={(event) => setTagInput(event.target.value)}
                          placeholder="prod"
                          list="tag-catalogue"
                          autoFocus
                          hint={
                            tagMovesFrom !== null
                              ? `This moves “${tagInput.trim()}” from v${tagMovesFrom}.`
                              : undefined
                          }
                          onKeyDown={(event) => {
                            if (event.key === 'Escape') cancelTagForm();
                          }}
                        />
                        <Cluster gap={2}>
                          <Button type="submit" size="sm" loading={assignTag.isPending}>
                            Assign
                          </Button>
                          <Button type="button" variant="ghost" size="sm" onClick={cancelTagForm}>
                            Cancel
                          </Button>
                        </Cluster>
                      </form>
                    ) : null}
                  </Fragment>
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
                  <Cluster gap={2}>
                    <Button
                      variant="secondary"
                      size="sm"
                      onClick={() => void onCopyVersion(selected)}
                    >
                      Copy
                    </Button>
                    {editable && selected.number !== latestNumber ? (
                      <Button
                        variant="secondary"
                        size="sm"
                        onClick={() => onLoadVersion(selected)}
                      >
                        Load into editor
                      </Button>
                    ) : null}
                    <Button variant="secondary" size="sm" onClick={() => setSelectedNumber(null)}>
                      Close
                    </Button>
                  </Cluster>
                </Cluster>
                {previousNumber !== null ? (
                  <SegmentedControl
                    value={previewMode}
                    onChange={setPreviewMode}
                    options={[
                      { value: 'content', label: 'Content' },
                      { value: 'diff', label: `Changes from v${previousNumber}` },
                    ]}
                    className="version-preview__mode"
                  />
                ) : null}
                {previewMode === 'diff' && previousNumber !== null ? (
                  previousQuery.isPending ? (
                    <Spinner />
                  ) : previousQuery.isError ? (
                    <RetryAlert
                      error={previousQuery.error}
                      onRetry={() => void previousQuery.refetch()}
                    />
                  ) : (
                    <VersionDiff before={previousQuery.data?.content} after={selected.content} />
                  )
                ) : (
                  <ContentView content={selected.content} format={selected.format} />
                )}
              </div>
            ) : null}
          </Card>

          <Card>
            <CardHeader
              title="Discussion"
              description={`${detail.commentCount} comment${detail.commentCount === 1 ? '' : 's'}`}
            />
            <CardBody>
              {commentsQuery.isError ? (
                <RetryAlert
                  error={commentsQuery.error}
                  onRetry={() => void commentsQuery.refetch()}
                />
              ) : comments.length === 0 ? (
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
                    formatDate: formatRelative,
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
        </Stack>
      </div>

      <Dialog
        open={detailsOpen}
        onClose={() => setDetailsOpen(false)}
        title="Details"
        description="Metadata, owners, and watchers."
        className="ds-dialog--lg"
      >
        {editable ? (
          <form onSubmit={onSaveDetails}>
            <Stack gap={3}>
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
              <Button
                type="submit"
                variant="secondary"
                size="sm"
                loading={savingDescription}
                disabled={!detailsChanged}
              >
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
              label="Add owner by email"
              type="email"
              value={ownerInput}
              onChange={(event) => setOwnerInput(event.target.value)}
              placeholder="teammate@example.com"
              list="owner-directory"
              autoComplete="off"
            />
            <datalist id="owner-directory">
              {directory.users
                .filter((user) => !detail.owners.includes(user.id))
                .map((user) => (
                  <option key={user.id} value={user.email} />
                ))}
            </datalist>
            <Button type="submit" variant="secondary" size="sm">
              Add owner
            </Button>
          </form>
        ) : null}
      </Dialog>

      <Dialog
        open={activityOpen}
        onClose={() => setActivityOpen(false)}
        title="Activity"
        description="Newest first."
        className="ds-dialog--lg"
      >
        {activityQuery.isError ? (
          <RetryAlert
            error={activityQuery.error}
            onRetry={() => void activityQuery.refetch()}
          />
        ) : activity.length === 0 ? (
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
                    <time dateTime={event.createdAt} title={formatDate(event.createdAt)}>
                      {formatRelative(event.createdAt)}
                    </time>
                  </div>
                </div>
              </li>
            ))}
          </ul>
        )}
      </Dialog>

      <Dialog
        open={noteOpen}
        onClose={() => setNoteOpen(false)}
        title="Save new version"
        description={`This appends v${(latestNumber ?? 0) + 1}. Add an optional note about what changed.`}
      >
        <form
          onSubmit={(event) => {
            event.preventDefault();
            saveContent();
          }}
        >
          <Stack gap={4}>
            <TextField
              label="Change note"
              value={message}
              onChange={(event) => setMessage(event.target.value)}
              placeholder="Why did this change?"
              autoFocus
            />
            <Cluster justify="flex-end">
              <Button
                type="button"
                variant="secondary"
                size="sm"
                onClick={() => setNoteOpen(false)}
              >
                Cancel
              </Button>
              <Button type="submit" size="sm" loading={saving}>
                Save version
              </Button>
            </Cluster>
          </Stack>
        </form>
      </Dialog>

      <Dialog
        open={consumeOpen}
        onClose={() => setConsumeOpen(false)}
        title="Consume this entry"
        description="Resolve the newest version or a tag over HTTP with a bearer token."
        className="ds-dialog--lg"
      >
        <Stack gap={3}>
          <ResolveSnippet label="newest" url={resolveUrl()} />
          {detail.tags.map((assignment) => (
            <ResolveSnippet
              key={assignment.tag}
              label={assignment.tag}
              url={resolveUrl(assignment.tag)}
            />
          ))}
        </Stack>
      </Dialog>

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
