-- API keys: creation, lookup by hash, revocation, and last-used tracking.

-- name: create_api_key
INSERT INTO api_keys (user_id, name, prefix, token_hash, expires_at)
VALUES (:user_id, :name, :prefix, :token_hash, :expires_at?)
RETURNING id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at;

-- name: list_api_keys_for_user
SELECT id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at
FROM api_keys
WHERE user_id = :user_id
ORDER BY created_at DESC, id DESC;

-- name: find_active_api_key_by_hash
SELECT id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at
FROM api_keys
WHERE token_hash = :token_hash
  AND revoked_at IS NULL
  AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP);

-- name: revoke_api_key
UPDATE api_keys
SET revoked_at = CURRENT_TIMESTAMP
WHERE id = :id AND user_id = :user_id AND revoked_at IS NULL
RETURNING id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at;

-- name: touch_api_key_last_used
UPDATE api_keys
SET last_used_at = CURRENT_TIMESTAMP
WHERE id = :id
  AND (last_used_at IS NULL
       OR last_used_at < CURRENT_TIMESTAMP - INTERVAL '1 hour');
