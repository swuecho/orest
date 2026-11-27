-- Registry entries and their versions, tags, owners, watchers, stars,
-- comments, and activity. list_registry_entries and is_registry_entry_starred
-- use EXISTS subqueries, which qb-pg-parse doesn't type: they are written by
-- hand in lib/infrastructure/queries_by_hand.ml.

-- name: create_registry_entry
INSERT INTO registry_entries (project_id, kind, name, description, created_by)
VALUES (:project_id, :kind, :name, :description?, :created_by)
RETURNING id, project_id, kind, name, description, visibility, status,
          archived_at, created_by, created_at, updated_at;

-- name: get_registry_entry
SELECT id, project_id, kind, name, description, visibility, status, archived_at,
       created_by, created_at, updated_at
FROM registry_entries
WHERE id = :id;

-- name: get_registry_entry_for_update
SELECT id, project_id, kind, name, description, visibility, status, archived_at,
       created_by, created_at, updated_at
FROM registry_entries
WHERE id = :id
FOR UPDATE;

-- name: update_registry_entry_metadata
UPDATE registry_entries
SET description = :description?,
    visibility = :visibility,
    status = :status,
    archived_at = CASE
      WHEN :status = 'archived' THEN COALESCE(archived_at, CURRENT_TIMESTAMP)
      ELSE NULL
    END,
    updated_at = CURRENT_TIMESTAMP
WHERE id = :id
RETURNING id, project_id, kind, name, description, visibility, status,
          archived_at, created_by, created_at, updated_at;

-- name: delete_registry_entry
DELETE FROM registry_entries WHERE id = :id;

-- name: create_registry_entry_version
INSERT INTO registry_entry_versions
  (entry_id, version_number, content, content_hash, format, message, author_id)
VALUES (:entry_id, :version_number, :content, :content_hash, :format, :message?, :author_id)
RETURNING id, entry_id, version_number, content, content_hash, format, message,
          author_id, created_at;

-- name: list_registry_entry_versions
SELECT id, entry_id, version_number, content, content_hash, format, message,
       author_id, created_at
FROM registry_entry_versions
WHERE entry_id = :entry_id
ORDER BY version_number DESC;

-- name: get_registry_entry_version
SELECT id, entry_id, version_number, content, content_hash, format, message,
       author_id, created_at
FROM registry_entry_versions
WHERE entry_id = :entry_id AND version_number = :version_number;

-- name: assign_registry_entry_tag
INSERT INTO registry_entry_tags (entry_id, tag, version_id, assigned_by, assigned_at)
VALUES (:entry_id, :tag, :version_id, :assigned_by, CURRENT_TIMESTAMP)
ON CONFLICT (entry_id, tag)
DO UPDATE SET version_id = EXCLUDED.version_id,
              assigned_by = EXCLUDED.assigned_by,
              assigned_at = CURRENT_TIMESTAMP;

-- name: unassign_registry_entry_tag
DELETE FROM registry_entry_tags WHERE entry_id = :entry_id AND tag = :tag;

-- name: list_registry_entry_tags
SELECT t.tag, t.version_id, v.version_number, t.assigned_by, t.assigned_at
FROM registry_entry_tags t
JOIN registry_entry_versions v ON v.id = t.version_id
WHERE t.entry_id = :entry_id
ORDER BY t.tag;

-- name: resolve_registry_entry_version
SELECT v.id, v.entry_id, v.version_number, v.content, v.content_hash, v.format,
       v.message, v.author_id, v.created_at
FROM registry_entry_versions v
JOIN registry_entry_tags t ON t.version_id = v.id
WHERE t.entry_id = :entry_id AND t.tag = :tag;

-- name: list_registry_entry_owners
SELECT user_id FROM registry_entry_owners WHERE entry_id = :entry_id ORDER BY created_at;

-- name: add_registry_entry_owner
INSERT INTO registry_entry_owners (entry_id, user_id, added_by)
VALUES (:entry_id, :user_id, :added_by?)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: remove_registry_entry_owner
DELETE FROM registry_entry_owners WHERE entry_id = :entry_id AND user_id = :user_id;

-- name: list_registry_entry_watchers
SELECT user_id FROM registry_entry_watchers WHERE entry_id = :entry_id ORDER BY created_at;

-- name: add_registry_entry_watcher
INSERT INTO registry_entry_watchers (entry_id, user_id)
VALUES (:entry_id, :user_id)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: remove_registry_entry_watcher
DELETE FROM registry_entry_watchers WHERE entry_id = :entry_id AND user_id = :user_id;

-- name: add_registry_entry_star
INSERT INTO registry_entry_stars (entry_id, user_id)
VALUES (:entry_id, :user_id)
ON CONFLICT (entry_id, user_id) DO NOTHING;

-- name: remove_registry_entry_star
DELETE FROM registry_entry_stars WHERE entry_id = :entry_id AND user_id = :user_id;

-- name: count_registry_entry_comments
SELECT COUNT(*) AS count FROM registry_entry_comments WHERE entry_id = :entry_id;

-- name: create_registry_entry_comment
INSERT INTO registry_entry_comments
  (entry_id, version_number, parent_id, author_id, body)
VALUES (:entry_id, :version_number?, :parent_id?, :author_id, :body)
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: list_registry_entry_comments
SELECT id, entry_id, version_number, parent_id, author_id, body, created_at,
       edited_at, resolved_at, resolved_by
FROM registry_entry_comments
WHERE entry_id = :entry_id
ORDER BY id;

-- name: get_registry_entry_comment
SELECT id, entry_id, version_number, parent_id, author_id, body, created_at,
       edited_at, resolved_at, resolved_by
FROM registry_entry_comments
WHERE id = :id;

-- name: update_registry_entry_comment
UPDATE registry_entry_comments
SET body = :body,
    edited_at = CURRENT_TIMESTAMP
WHERE id = :id AND entry_id = :entry_id
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: delete_registry_entry_comment
DELETE FROM registry_entry_comments WHERE id = :id AND entry_id = :entry_id;

-- name: resolve_registry_entry_comment
UPDATE registry_entry_comments
SET resolved_at = CURRENT_TIMESTAMP,
    resolved_by = :resolved_by?
WHERE id = :id AND entry_id = :entry_id
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: unresolve_registry_entry_comment
UPDATE registry_entry_comments
SET resolved_at = NULL,
    resolved_by = NULL
WHERE id = :id AND entry_id = :entry_id
RETURNING id, entry_id, version_number, parent_id, author_id, body, created_at,
          edited_at, resolved_at, resolved_by;

-- name: create_registry_activity
INSERT INTO registry_activity (project_id, entry_id, actor_id, verb, summary, metadata)
VALUES (:project_id, :entry_id?, :actor_id?, :verb, :summary, :metadata::jsonb)
RETURNING id, project_id, entry_id, actor_id, verb, summary,
          metadata::text AS metadata, created_at;

-- name: list_project_activity
SELECT id, project_id, entry_id, actor_id, verb, summary,
       metadata::text AS metadata, created_at
FROM registry_activity
WHERE project_id = :project_id
ORDER BY id DESC
LIMIT :activity_limit OFFSET :activity_offset;

-- name: list_entry_activity
SELECT id, project_id, entry_id, actor_id, verb, summary,
       metadata::text AS metadata, created_at
FROM registry_activity
WHERE project_id = :project_id AND entry_id = :entry_id
ORDER BY id DESC
LIMIT :activity_limit OFFSET :activity_offset;
