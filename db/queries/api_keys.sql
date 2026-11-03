-- API keys: creation, lookup by hash, revocation, and last-used tracking.

-- name: CreateApiKey :one
INSERT INTO api_keys (user_id, name, prefix, token_hash, expires_at)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at;

-- name: ListApiKeysForUser :many
SELECT id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at
FROM api_keys
WHERE user_id = $1
ORDER BY created_at DESC, id DESC;

-- name: FindActiveApiKeyByHash :many
SELECT id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at
FROM api_keys
WHERE token_hash = $1
  AND revoked_at IS NULL
  AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP);

-- name: RevokeApiKey :many
UPDATE api_keys
SET revoked_at = CURRENT_TIMESTAMP
WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL
RETURNING id, user_id, name, prefix, created_at, last_used_at, expires_at, revoked_at;

-- name: TouchApiKeyLastUsed :exec
UPDATE api_keys
SET last_used_at = CURRENT_TIMESTAMP
WHERE id = $1
  AND (last_used_at IS NULL
       OR last_used_at < CURRENT_TIMESTAMP - INTERVAL '1 hour');
