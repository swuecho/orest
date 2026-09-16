import type { RegistryComment } from '@api';
import { asCommentId, type CommentId } from '../api/ids';
import { Avatar, Badge, Button, Cluster, Stack, Textarea, cx } from '../design-system';

export type CommentNode = RegistryComment & { replies: CommentNode[] };

/**
 * Turns the flat, id-ordered comment list into a tree using `parentId`.
 * Comments whose parent is missing from the list (should not happen, since the
 * database cascades deletes) are treated as roots.
 */
export function buildCommentTree(comments: RegistryComment[]): CommentNode[] {
  const nodes = new Map<string, CommentNode>();
  for (const comment of comments) nodes.set(comment.id, { ...comment, replies: [] });

  const roots: CommentNode[] = [];
  for (const comment of comments) {
    const node = nodes.get(comment.id);
    if (!node) continue;
    const parent = comment.parentId != null ? nodes.get(comment.parentId) : undefined;
    if (parent) parent.replies.push(node);
    else roots.push(node);
  }
  return roots;
}

/** Total number of descendants, used to warn before a cascading delete. */
export function countDescendants(comments: RegistryComment[], commentId: string): number {
  const children = comments.filter((comment) => comment.parentId === commentId);
  return children.reduce(
    (total, child) => total + 1 + countDescendants(comments, child.id),
    0,
  );
}

export type CommentActions = {
  editable: boolean;
  currentUserId: string | null;
  isAdmin: boolean;
  editingId: string | null;
  editBody: string;
  setEditBody: (value: string) => void;
  onStartEdit: (comment: RegistryComment) => void;
  onCancelEdit: () => void;
  onSaveEdit: (commentId: string) => void;
  onDelete: (comment: RegistryComment) => void;
  onToggleResolve: (comment: RegistryComment) => void;
  authorName: (userId: string) => string;
  authorImage: (userId: string) => string | undefined;
  replyParentId: CommentId | null;
  replyBody: string;
  setReplyBody: (value: string) => void;
  onStartReply: (comment: RegistryComment) => void;
  onCancelReply: () => void;
  onSubmitReply: (parentId: CommentId) => void;
  submittingReply: boolean;
  formatDate: (value: string) => string;
};

function CommentNodeView({
  node,
  depth,
  actions,
}: {
  node: CommentNode;
  depth: number;
  actions: CommentActions;
}) {
  const { currentUserId, isAdmin, editingId, editBody, replyParentId, replyBody } = actions;
  const authored = currentUserId === node.authorId;
  const editing = editingId === node.id;
  const replying = replyParentId === node.id;
  const authorName = actions.authorName(node.authorId);

  return (
    <li className={cx('comment', node.resolvedAt && 'comment--resolved')}>
      <div className="comment__head">
        <Avatar name={authorName} src={actions.authorImage(node.authorId)} />
        <span className="comment__author">{authorName}</span>
        {node.version != null ? <Badge tone="neutral">v{node.version}</Badge> : null}
        {node.resolvedAt ? <Badge tone="success">resolved</Badge> : null}
        <span className="ds-muted ds-small">{actions.formatDate(node.createdAt)}</span>
        {node.editedAt ? <span className="ds-muted ds-small">· edited</span> : null}
      </div>

      {editing ? (
        <Stack gap={2}>
          <Textarea
            value={editBody}
            onChange={(event) => actions.setEditBody(event.target.value)}
          />
          <Cluster>
            <Button size="sm" onClick={() => actions.onSaveEdit(node.id)}>
              Save
            </Button>
            <Button size="sm" variant="ghost" onClick={actions.onCancelEdit}>
              Cancel
            </Button>
          </Cluster>
        </Stack>
      ) : (
        <p className="comment__body">{node.body}</p>
      )}

      <div className="comment__actions">
        {actions.editable && !editing ? (
          <Button variant="ghost" size="sm" onClick={() => actions.onStartReply(node)}>
            Reply
          </Button>
        ) : null}
        {authored && !editing ? (
          <Button variant="ghost" size="sm" onClick={() => actions.onStartEdit(node)}>
            Edit
          </Button>
        ) : null}
        {authored || isAdmin ? (
          <Button variant="ghost" size="sm" onClick={() => actions.onToggleResolve(node)}>
            {node.resolvedAt ? 'Unresolve' : 'Resolve'}
          </Button>
        ) : null}
        {authored || isAdmin ? (
          <Button variant="danger-ghost" size="sm" onClick={() => actions.onDelete(node)}>
            Delete
          </Button>
        ) : null}
      </div>

      {replying ? (
        <form
          className="comment-reply"
          onSubmit={(event) => {
            event.preventDefault();
            actions.onSubmitReply(asCommentId(node.id));
          }}
        >
          <Textarea
            value={replyBody}
            onChange={(event) => actions.setReplyBody(event.target.value)}
            placeholder={`Reply to ${authorName}…`}
            aria-label={`Reply to comment ${node.id}`}
            autoFocus
          />
          <Cluster justify="flex-end">
            <Button size="sm" variant="ghost" onClick={actions.onCancelReply}>
              Cancel
            </Button>
            <Button
              size="sm"
              type="submit"
              loading={actions.submittingReply}
              disabled={!replyBody.trim()}
            >
              Reply
            </Button>
          </Cluster>
        </form>
      ) : null}

      {node.replies.length > 0 ? (
        <ul className={cx('comment-list', depth < 2 && 'comment-list--nested')}>
          {node.replies.map((reply) => (
            <CommentNodeView key={reply.id} node={reply} depth={depth + 1} actions={actions} />
          ))}
        </ul>
      ) : null}
    </li>
  );
}

/** Renders a comment tree; nesting is capped visually at two indent levels. */
export function CommentThread({
  nodes,
  actions,
}: {
  nodes: CommentNode[];
  actions: CommentActions;
}) {
  return (
    <ul className="comment-list">
      {nodes.map((node) => (
        <CommentNodeView key={node.id} node={node} depth={0} actions={actions} />
      ))}
    </ul>
  );
}
