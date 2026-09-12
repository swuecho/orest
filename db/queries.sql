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
INSERT INTO registry_entries (kind, name, description, created_by)
VALUES ($1, $2, $3, $4)
RETURNING id, kind, name, description, created_by, created_at, updated_at;

-- name: GetRegistryEntry :many
SELECT id, kind, name, description, created_by, created_at, updated_at
FROM registry_entries
WHERE id = $1;

-- name: GetRegistryEntryForUpdate :many
SELECT id, kind, name, description, created_by, created_at, updated_at
FROM registry_entries
WHERE id = $1
FOR UPDATE;

-- name: ListRegistryEntries :many
SELECT e.id, e.kind, e.name, e.description, e.created_by, e.created_at, e.updated_at
FROM registry_entries e
WHERE (sqlc.narg(kind)::text IS NULL OR e.kind = sqlc.narg(kind))
  AND (sqlc.narg(tag)::text IS NULL OR EXISTS (
        SELECT 1 FROM registry_entry_tags t WHERE t.entry_id = e.id AND t.tag = sqlc.narg(tag)))
  AND (sqlc.narg(query)::text IS NULL OR e.name ILIKE '%' || sqlc.narg(query) || '%')
ORDER BY e.kind, e.name
LIMIT sqlc.arg(entry_limit) OFFSET sqlc.arg(entry_offset);

-- name: UpdateRegistryEntryDescription :many
UPDATE registry_entries
SET description = $1,
    updated_at = CURRENT_TIMESTAMP
WHERE id = $2
RETURNING id, kind, name, description, created_by, created_at, updated_at;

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
DELETE FROM registry_entry_tags WHERE tag = $1;

-- name: ListRegistryTags :many
SELECT DISTINCT tag FROM registry_entry_tags ORDER BY tag;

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
