-- Application users: registration, lookup, and profile updates.

-- name: create_app_user
INSERT INTO app_users (email, username, password_hash)
VALUES (:email, :username, :password_hash)
RETURNING id, email, username, password_hash, bio, image;

-- name: find_app_user_by_email
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE email = :email;

-- name: find_app_user_by_id
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE id = :id;

-- name: update_app_user
UPDATE app_users
SET email = COALESCE(:email?, email),
    username = COALESCE(:username?, username),
    password_hash = COALESCE(:password_hash?, password_hash),
    bio = CASE WHEN :set_bio::boolean THEN :bio?::text ELSE bio END,
    image = CASE WHEN :set_image::boolean THEN :image?::text ELSE image END
WHERE id = :id
RETURNING id AS user_id, email AS user_email, username AS user_username,
          password_hash AS user_password_hash, bio AS user_bio, image AS user_image;

-- name: find_app_user_by_username
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE username = :username;
