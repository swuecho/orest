-- +migrate up
-- Machine credentials: long-lived bearer tokens for services. Only the SHA-256 of
-- the secret is stored; the short prefix is for display and identification.
CREATE TABLE api_keys (
  id BIGSERIAL PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  prefix TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_used_at TIMESTAMPTZ,
  expires_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ
);

CREATE INDEX api_keys_user_idx ON api_keys(user_id, created_at DESC);

-- +migrate down
DROP TABLE IF EXISTS api_keys;
