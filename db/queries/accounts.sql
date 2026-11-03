-- Application users: registration, lookup, and profile updates.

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

-- name: FindAppUserByUsername :many
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE username = $1;
