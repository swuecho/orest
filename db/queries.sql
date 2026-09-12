-- name: CreateTodo :one
INSERT INTO todos (title, completed, todo_order)
VALUES ($1, $2, $3)
RETURNING todos.id, todos.title, todos.completed, todos.todo_order AS "order";

-- name: ListTodos :many
SELECT id, title, completed, todo_order AS "order"
FROM todos
ORDER BY id;

-- name: GetTodo :many
SELECT id, title, completed, todo_order AS "order"
FROM todos
WHERE id = $1;

-- name: PatchTodo :many
UPDATE todos
SET title = COALESCE(sqlc.narg(title), title),
    completed = COALESCE(sqlc.narg(completed), completed),
    todo_order = COALESCE(sqlc.narg(todo_order), todo_order)
WHERE id = sqlc.arg(id)
RETURNING todos.id, todos.title, todos.completed, todos.todo_order AS "order";

-- name: DeleteTodo :exec
DELETE FROM todos WHERE id = $1;

-- name: DeleteAllTodos :exec
DELETE FROM todos;

-- name: CreateAppUser :one
INSERT INTO app_users (email, username, password_hash)
VALUES ($1, $2, $3)
RETURNING id, email, username, password_hash, bio, image;

-- name: FindAppUserByEmail :many
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE email = $1;

-- name: FindAppUserById :many
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE id = $1;

-- name: UpdateAppUser :many
UPDATE app_users
SET email = COALESCE(sqlc.narg(email), email),
    username = COALESCE(sqlc.narg(username), username),
    password_hash = COALESCE(sqlc.narg(password_hash), password_hash),
    bio = CASE WHEN sqlc.arg(set_bio)::boolean THEN sqlc.narg(bio) ELSE bio END,
    image = CASE WHEN sqlc.arg(set_image)::boolean THEN sqlc.narg(image) ELSE image END
WHERE id = sqlc.arg(id)
RETURNING id AS user_id, email AS user_email, username AS user_username,
          password_hash AS user_password_hash, bio AS user_bio, image AS user_image;

-- name: GetProfile :many
SELECT u.id, u.username, u.bio, u.image,
       EXISTS (
         SELECT 1 FROM follows f
         WHERE f.follower_id = sqlc.narg(viewer_id) AND f.followed_id = u.id
       ) AS following
FROM app_users u WHERE u.username = sqlc.arg(username);

-- name: FollowUser :exec
INSERT INTO follows (follower_id, followed_id)
SELECT sqlc.arg(follower_id), id FROM app_users WHERE username = sqlc.arg(username)
ON CONFLICT DO NOTHING;

-- name: UnfollowUser :exec
DELETE FROM follows
WHERE follower_id = sqlc.arg(follower_id)
  AND followed_id = (SELECT id FROM app_users WHERE username = sqlc.arg(username));

-- name: CreateArticle :one
INSERT INTO articles (slug, title, description, body, author_id)
VALUES ($1, $2, $3, $4, $5)
RETURNING id;

-- name: AddArticleTag :exec
INSERT INTO article_tags (article_id, tag) VALUES ($1, $2)
ON CONFLICT DO NOTHING;

-- name: DeleteArticleTags :exec
DELETE FROM article_tags WHERE article_id = $1;

-- name: GetArticle :many
SELECT a.id, a.slug, a.title, a.description, a.body, a.created_at, a.updated_at,
       u.id AS author_id, u.username AS author_username, u.bio AS author_bio,
       u.image AS author_image,
       EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = sqlc.narg(viewer_id) AND f.followed_id = u.id) AS following,
       EXISTS (SELECT 1 FROM favorites fv WHERE fv.user_id = sqlc.narg(viewer_id) AND fv.article_id = a.id) AS favorited,
       (SELECT COUNT(*) FROM favorites fc WHERE fc.article_id = a.id) AS favorites_count,
       ARRAY(SELECT t.tag FROM article_tags t WHERE t.article_id = a.id ORDER BY t.tag)::text[] AS tag_list
FROM articles a JOIN app_users u ON u.id = a.author_id
WHERE a.slug = sqlc.arg(slug);

-- name: ListArticles :many
SELECT a.id, a.slug, a.title, a.description, a.body, a.created_at, a.updated_at,
       u.id AS author_id, u.username AS author_username, u.bio AS author_bio,
       u.image AS author_image,
       EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = sqlc.narg(viewer_id) AND f.followed_id = u.id) AS following,
       EXISTS (SELECT 1 FROM favorites fv WHERE fv.user_id = sqlc.narg(viewer_id) AND fv.article_id = a.id) AS favorited,
       (SELECT COUNT(*) FROM favorites fc WHERE fc.article_id = a.id) AS favorites_count,
       ARRAY(SELECT t.tag FROM article_tags t WHERE t.article_id = a.id ORDER BY t.tag)::text[] AS tag_list
FROM articles a JOIN app_users u ON u.id = a.author_id
WHERE (sqlc.narg(tag)::text IS NULL OR EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id AND t.tag = sqlc.narg(tag)))
  AND (sqlc.narg(author)::text IS NULL OR u.username = sqlc.narg(author))
  AND (sqlc.narg(favorited_by)::text IS NULL OR EXISTS (
        SELECT 1 FROM favorites fv JOIN app_users fu ON fu.id = fv.user_id
        WHERE fv.article_id = a.id AND fu.username = sqlc.narg(favorited_by)))
ORDER BY a.created_at DESC
LIMIT sqlc.arg(article_limit) OFFSET sqlc.arg(article_offset);

-- name: CountArticles :one
SELECT COUNT(*)
FROM articles a JOIN app_users u ON u.id = a.author_id
WHERE (sqlc.narg(tag)::text IS NULL OR EXISTS (SELECT 1 FROM article_tags t WHERE t.article_id = a.id AND t.tag = sqlc.narg(tag)))
  AND (sqlc.narg(author)::text IS NULL OR u.username = sqlc.narg(author))
  AND (sqlc.narg(favorited_by)::text IS NULL OR EXISTS (
        SELECT 1 FROM favorites fv JOIN app_users fu ON fu.id = fv.user_id
        WHERE fv.article_id = a.id AND fu.username = sqlc.narg(favorited_by)));

-- name: FeedArticles :many
SELECT a.id, a.slug, a.title, a.description, a.body, a.created_at, a.updated_at,
       u.id AS author_id, u.username AS author_username, u.bio AS author_bio,
       u.image AS author_image, TRUE AS following,
       EXISTS (SELECT 1 FROM favorites fv WHERE fv.user_id = sqlc.arg(viewer_id) AND fv.article_id = a.id) AS favorited,
       (SELECT COUNT(*) FROM favorites fc WHERE fc.article_id = a.id) AS favorites_count,
       ARRAY(SELECT t.tag FROM article_tags t WHERE t.article_id = a.id ORDER BY t.tag)::text[] AS tag_list
FROM articles a
JOIN app_users u ON u.id = a.author_id
JOIN follows f ON f.followed_id = a.author_id AND f.follower_id = sqlc.arg(viewer_id)
ORDER BY a.created_at DESC
LIMIT sqlc.arg(article_limit) OFFSET sqlc.arg(article_offset);

-- name: CountFeedArticles :one
SELECT COUNT(*) FROM articles a
JOIN follows f ON f.followed_id = a.author_id AND f.follower_id = sqlc.arg(viewer_id);

-- name: UpdateArticle :many
UPDATE articles
SET slug = COALESCE(sqlc.narg(new_slug), slug),
    title = COALESCE(sqlc.narg(title), title),
    description = COALESCE(sqlc.narg(description), description),
    body = COALESCE(sqlc.narg(body), body),
    updated_at = CURRENT_TIMESTAMP
WHERE slug = sqlc.arg(slug) AND author_id = sqlc.arg(author_id)
RETURNING id, slug;

-- name: DeleteArticle :exec
DELETE FROM articles WHERE slug = $1 AND author_id = $2;

-- name: FavoriteArticle :exec
INSERT INTO favorites (user_id, article_id)
SELECT sqlc.arg(user_id), id FROM articles WHERE slug = sqlc.arg(slug)
ON CONFLICT DO NOTHING;

-- name: UnfavoriteArticle :exec
DELETE FROM favorites
WHERE user_id = sqlc.arg(user_id)
  AND article_id = (SELECT id FROM articles WHERE slug = sqlc.arg(slug));

-- name: CreateComment :one
INSERT INTO comments (article_id, author_id, body)
SELECT a.id, sqlc.arg(author_id), sqlc.arg(body) FROM articles a WHERE a.slug = sqlc.arg(slug)
RETURNING id;

-- name: GetComment :many
SELECT c.id, c.article_id, c.author_id, c.body, c.created_at, c.updated_at,
       u.username AS author_username, u.bio AS author_bio, u.image AS author_image,
       EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = sqlc.narg(viewer_id) AND f.followed_id = u.id) AS following
FROM comments c JOIN app_users u ON u.id = c.author_id
WHERE c.id = sqlc.arg(id);

-- name: ListComments :many
SELECT c.id, c.article_id, c.author_id, c.body, c.created_at, c.updated_at,
       u.username AS author_username, u.bio AS author_bio, u.image AS author_image,
       EXISTS (SELECT 1 FROM follows f WHERE f.follower_id = sqlc.narg(viewer_id) AND f.followed_id = u.id) AS following
FROM comments c
JOIN app_users u ON u.id = c.author_id
JOIN articles a ON a.id = c.article_id
WHERE a.slug = sqlc.arg(slug)
ORDER BY c.created_at ASC;

-- name: DeleteComment :exec
DELETE FROM comments WHERE id = $1 AND author_id = $2;

-- name: ListTags :many
SELECT DISTINCT tag FROM article_tags ORDER BY tag;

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

-- name: DeleteRegistryTag :exec
DELETE FROM registry_entry_tags t
USING registry_entries e
WHERE t.entry_id = e.id AND e.project_id = $1 AND t.tag = $2;

-- name: ListRegistryTags :many
SELECT DISTINCT t.tag
FROM registry_entry_tags t
JOIN registry_entries e ON e.id = t.entry_id
WHERE e.project_id = $1
ORDER BY t.tag;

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

-- name: CreateTeam :one
INSERT INTO teams (slug, name, is_personal, created_by)
VALUES ($1, $2, $3, $4)
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: GetTeamById :many
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE id = $1;

-- name: GetTeamBySlug :many
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE slug = $1;

-- name: ListTeamsForUser :many
SELECT t.id, t.slug, t.name, t.is_personal, t.created_by, t.created_at
FROM teams t
JOIN team_members m ON m.team_id = t.id
WHERE m.user_id = $1
ORDER BY t.name;

-- name: UpdateTeam :many
UPDATE teams
SET name = $1
WHERE id = $2
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: DeleteTeam :exec
DELETE FROM teams WHERE id = $1;

-- name: AddTeamMember :exec
INSERT INTO team_members (team_id, user_id, role)
VALUES ($1, $2, $3)
ON CONFLICT (team_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: RemoveTeamMember :exec
DELETE FROM team_members WHERE team_id = $1 AND user_id = $2;

-- name: ListTeamMembers :many
SELECT team_id, user_id, role, created_at
FROM team_members
WHERE team_id = $1
ORDER BY created_at;

-- name: GetTeamRole :many
SELECT role FROM team_members WHERE team_id = $1 AND user_id = $2;

-- name: CreateProject :one
INSERT INTO projects (team_id, slug, name, description, created_by)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: GetProjectById :many
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE id = $1;

-- name: GetProjectBySlug :many
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE slug = $1;

-- name: ListProjectsForUser :many
SELECT p.id, p.team_id, p.slug, p.name, p.description, p.settings, p.created_by,
       p.created_at, p.archived_at
FROM projects p
LEFT JOIN team_members tm ON tm.team_id = p.team_id AND tm.user_id = $1
LEFT JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = $1
WHERE tm.user_id = $1 OR pm.user_id = $1
ORDER BY p.name;

-- name: UpdateProject :many
UPDATE projects
SET name = $1,
    description = $2
WHERE id = $3
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: DeleteProject :exec
DELETE FROM projects WHERE id = $1;

-- name: AddProjectMember :exec
INSERT INTO project_members (project_id, user_id, role)
VALUES ($1, $2, $3)
ON CONFLICT (project_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: RemoveProjectMember :exec
DELETE FROM project_members WHERE project_id = $1 AND user_id = $2;

-- name: ListProjectMembers :many
SELECT project_id, user_id, role, created_at
FROM project_members
WHERE project_id = $1
ORDER BY created_at;

-- name: GetProjectRole :many
SELECT role FROM project_members WHERE project_id = $1 AND user_id = $2;

-- name: ListTeamUsers :many
SELECT u.id, u.username, u.image
FROM app_users u
JOIN team_members tm ON tm.user_id = u.id
WHERE tm.team_id = $1
ORDER BY u.username;

-- name: ListProjectUsers :many
SELECT DISTINCT u.id, u.username, u.image
FROM app_users u
WHERE u.id IN (
  SELECT pm.user_id FROM project_members pm WHERE pm.project_id = $1
  UNION
  SELECT o.user_id FROM registry_entry_owners o
    JOIN registry_entries e ON e.id = o.entry_id WHERE e.project_id = $1
  UNION
  SELECT w.user_id FROM registry_entry_watchers w
    JOIN registry_entries e ON e.id = w.entry_id WHERE e.project_id = $1
  UNION
  SELECT c.author_id FROM registry_entry_comments c
    JOIN registry_entries e ON e.id = c.entry_id WHERE e.project_id = $1
  UNION
  SELECT v.author_id FROM registry_entry_versions v
    JOIN registry_entries e ON e.id = v.entry_id WHERE e.project_id = $1
  UNION
  SELECT a.actor_id FROM registry_activity a
    WHERE a.project_id = $1 AND a.actor_id IS NOT NULL
  UNION
  SELECT c.resolved_by FROM registry_entry_comments c
    JOIN registry_entries e ON e.id = c.entry_id
    WHERE e.project_id = $1 AND c.resolved_by IS NOT NULL
)
ORDER BY u.username;

-- name: UpsertProjectTag :exec
INSERT INTO project_tags
  (project_id, name, display_name, color, protected, position, created_by)
VALUES ($1, $2, $3, $4, $5, $6, $7)
ON CONFLICT (project_id, name)
DO UPDATE SET display_name = EXCLUDED.display_name,
              color = EXCLUDED.color,
              protected = EXCLUDED.protected,
              position = EXCLUDED.position;

-- name: ListProjectTags :many
SELECT project_id, name, display_name, color, protected, position, created_by,
       created_at
FROM project_tags
WHERE project_id = $1
ORDER BY position, name;

-- name: DeleteProjectTag :exec
DELETE FROM project_tags WHERE project_id = $1 AND name = $2;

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
