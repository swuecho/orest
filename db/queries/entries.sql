-- Registry entries and their versions, tags, owners, watchers, stars,
-- comments, and activity.

-- name: CreateRegistryEntry :one
INSERT INTO registry_entries (project_id, kind, name, description, created_by)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, project_id, kind, name, description, visibility, status,
          archived_at, created_by, created_at, updated_at;

-- name: GetRegistryEntry :many
SELECT id, project_id, kind, name, description, visibility, status, archived_at,
       created_by, created_at, updated_at
FROM registry_entries
WHERE id = $1;

-- name: GetRegistryEntryForUpdate :many
SELECT id, project_id, kind, name, description, visibility, status, archived_at,
       created_by, created_at, updated_at
FROM registry_entries
WHERE id = $1
FOR UPDATE;

-- name: ListRegistryEntries :many
SELECT e.id, e.project_id, e.kind, e.name, e.description, e.visibility,
       e.status, e.archived_at, e.created_by, e.created_at, e.updated_at
FROM registry_entries e
WHERE e.project_id = sqlc.arg(project_id)
  AND (sqlc.narg(kind)::text IS NULL OR e.kind = sqlc.narg(kind))
  AND (sqlc.narg(tag)::text IS NULL OR EXISTS (
        SELECT 1 FROM registry_entry_tags t WHERE t.entry_id = e.id AND t.tag = sqlc.narg(tag)))
  AND (sqlc.narg(status)::text IS NULL OR e.status = sqlc.narg(status))
  AND (sqlc.narg(starred_by)::bigint IS NULL OR EXISTS (
        SELECT 1 FROM registry_entry_stars s
        WHERE s.entry_id = e.id AND s.user_id = sqlc.narg(starred_by)))
  AND (sqlc.narg(query)::text IS NULL OR e.name ILIKE '%' || sqlc.narg(query) || '%')
ORDER BY e.kind, e.name
LIMIT sqlc.arg(entry_limit) OFFSET sqlc.arg(entry_offset);

-- name: UpdateRegistryEntryMetadata :many
UPDATE registry_entries
SET description = $1,
    visibility = $2,
    status = $3,
    archived_at = CASE
      WHEN $3 = 'archived' THEN COALESCE(archived_at, CURRENT_TIMESTAMP)
      ELSE NULL
    END,
    updated_at = CURRENT_TIMESTAMP
WHERE id = $4
RETURNING id, project_id, kind, name, description, visibility, status,
          archived_at, created_by, created_at, updated_at;

-- name: DeleteRegistryEntry :exec
DELETE FROM registry_entries WHERE id = $1;

-- name: CreateRegistryEntryVersion :one
INSERT INTO registry_entry_versions
  (entry_id, version_number, content, content_hash, format, message, author_id)
VALUES ($1, $2, $3, $4, $5, $6, $7)
RETURNING id, entry_id, version_number, content, content_hash, format, message,
          author_id, created_at;

-- name: ListRegistryEntryVersions :many
SELECT id, entry_id, version_number, content, content_hash, format, message,
       author_id, created_at
FROM registry_entry_versions
WHERE entry_id = $1
ORDER BY version_number DESC;

-- name: GetRegistryEntryVersion :many
SELECT id, entry_id, version_number, content, content_hash, format, message,
       author_id, created_at
FROM registry_entry_versions
WHERE entry_id = $1 AND version_number = $2;

-- name: AssignRegistryEntryTag :exec
INSERT INTO registry_entry_tags (entry_id, tag, version_id, assigned_by, assigned_at)
VALUES ($1, $2, $3, $4, CURRENT_TIMESTAMP)
ON CONFLICT (entry_id, tag)
DO UPDATE SET version_id = EXCLUDED.version_id,
              assigned_by = EXCLUDED.assigned_by,
              assigned_at = CURRENT_TIMESTAMP;

-- name: UnassignRegistryEntryTag :exec
DELETE FROM registry_entry_tags WHERE entry_id = $1 AND tag = $2;

-- name: ListRegistryEntryTags :many
SELECT t.tag, t.version_id, v.version_number, t.assigned_by, t.assigned_at
FROM registry_entry_tags t
JOIN registry_entry_versions v ON v.id = t.version_id
WHERE t.entry_id = $1
ORDER BY t.tag;

-- name: ResolveRegistryEntryVersion :many
SELECT v.id, v.entry_id, v.version_number, v.content, v.content_hash, v.format,
       v.message, v.author_id, v.created_at
FROM registry_entry_versions v
JOIN registry_entry_tags t ON t.version_id = v.id
WHERE t.entry_id = $1 AND t.tag = $2;

-- name: ListRegistryEntryOwners :many
SELECT user_id FROM registry_entry_owners WHERE entry_id = $1 ORDER BY created_at;

-- name: AddRegistryEntryOwner :exec
INSERT INTO registry_entry_owners (entry_id, user_id, added_by)
VALUES ($1, $2, $3)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: RemoveRegistryEntryOwner :exec
DELETE FROM registry_entry_owners WHERE entry_id = $1 AND user_id = $2;

-- name: ListRegistryEntryWatchers :many
SELECT user_id FROM registry_entry_watchers WHERE entry_id = $1 ORDER BY created_at;

-- name: AddRegistryEntryWatcher :exec
INSERT INTO registry_entry_watchers (entry_id, user_id)
VALUES ($1, $2)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: RemoveRegistryEntryWatcher :exec
DELETE FROM registry_entry_watchers WHERE entry_id = $1 AND user_id = $2;

-- name: AddRegistryEntryStar :exec
INSERT INTO registry_entry_stars (entry_id, user_id)
VALUES ($1, $2)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: RemoveRegistryEntryStar :exec
DELETE FROM registry_entry_stars WHERE entry_id = $1 AND user_id = $2;

-- name: IsRegistryEntryStarred :many
SELECT EXISTS (
  SELECT 1 FROM registry_entry_stars WHERE entry_id = $1 AND user_id = $2
) AS starred;

-- name: CountRegistryEntryComments :many
SELECT COUNT(*) AS count FROM registry_entry_comments WHERE entry_id = $1;

-- name: CreateRegistryEntryComment :one
INSERT INTO registry_entry_comments
  (entry_id, version_number, parent_id, author_id, body)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: ListRegistryEntryComments :many
SELECT id, entry_id, version_number, parent_id, author_id, body, created_at,
       edited_at, resolved_at, resolved_by
FROM registry_entry_comments
WHERE entry_id = $1
ORDER BY id;

-- name: GetRegistryEntryComment :many
SELECT id, entry_id, version_number, parent_id, author_id, body, created_at,
       edited_at, resolved_at, resolved_by
FROM registry_entry_comments
WHERE id = $1;

-- name: UpdateRegistryEntryComment :many
UPDATE registry_entry_comments
SET body = $1,
    edited_at = CURRENT_TIMESTAMP
WHERE id = $2 AND entry_id = $3
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: DeleteRegistryEntryComment :exec
DELETE FROM registry_entry_comments WHERE id = $1 AND entry_id = $2;

-- name: ResolveRegistryEntryComment :many
UPDATE registry_entry_comments
SET resolved_at = CURRENT_TIMESTAMP,
    resolved_by = $1
WHERE id = $2 AND entry_id = $3
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: UnresolveRegistryEntryComment :many
UPDATE registry_entry_comments
SET resolved_at = NULL,
    resolved_by = NULL
WHERE id = $1 AND entry_id = $2
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: CreateRegistryActivity :one
INSERT INTO registry_activity (project_id, entry_id, actor_id, verb, summary, metadata)
VALUES ($1, $2, $3, $4, $5, $6::jsonb)
RETURNING id, project_id, entry_id, actor_id, verb, summary,
          metadata::text AS metadata, created_at;

-- name: ListProjectActivity :many
SELECT id, project_id, entry_id, actor_id, verb, summary,
       metadata::text AS metadata, created_at
FROM registry_activity
WHERE project_id = $1
ORDER BY id DESC
LIMIT $2 OFFSET $3;

-- name: ListEntryActivity :many
SELECT id, project_id, entry_id, actor_id, verb, summary,
       metadata::text AS metadata, created_at
FROM registry_activity
WHERE project_id = $1 AND entry_id = $2
ORDER BY id DESC
LIMIT $3 OFFSET $4;
