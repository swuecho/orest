-- +migrate up
CREATE TABLE registry_entry_owners (
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  added_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_watchers (
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_stars (
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_comments (
  id BIGSERIAL PRIMARY KEY,
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  version_number INTEGER,
  parent_id BIGINT REFERENCES registry_entry_comments(id) ON DELETE CASCADE,
  author_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  edited_at TIMESTAMPTZ,
  resolved_at TIMESTAMPTZ,
  resolved_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL
);

CREATE TABLE registry_activity (
  id BIGSERIAL PRIMARY KEY,
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  entry_id BIGINT REFERENCES registry_entries(id) ON DELETE CASCADE,
  actor_id BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  verb TEXT NOT NULL,
  summary TEXT NOT NULL,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX registry_entry_comments_entry_idx
  ON registry_entry_comments(entry_id, id);
CREATE INDEX registry_entry_stars_user_idx ON registry_entry_stars(user_id);
CREATE INDEX registry_entry_watchers_user_idx ON registry_entry_watchers(user_id);
CREATE INDEX registry_entry_owners_user_idx ON registry_entry_owners(user_id);
CREATE INDEX registry_activity_project_idx
  ON registry_activity(project_id, id DESC);
CREATE INDEX registry_activity_entry_idx ON registry_activity(entry_id, id DESC);

-- +migrate down
DROP TABLE registry_activity;
DROP TABLE registry_entry_comments;
DROP TABLE registry_entry_stars;
DROP TABLE registry_entry_watchers;
DROP TABLE registry_entry_owners;
