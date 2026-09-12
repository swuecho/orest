-- +migrate up
CREATE TABLE registry_entries (
  id BIGSERIAL PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('config', 'template', 'prompt')),
  name TEXT NOT NULL,
  description TEXT,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (kind, name)
);

CREATE TABLE registry_entry_versions (
  id BIGSERIAL PRIMARY KEY,
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  version_number INTEGER NOT NULL,
  content TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  format TEXT NOT NULL DEFAULT 'text'
    CHECK (format IN ('text', 'json', 'yaml', 'markdown')),
  message TEXT,
  author_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (entry_id, version_number)
);

CREATE TABLE registry_entry_tags (
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  tag TEXT NOT NULL,
  version_id BIGINT NOT NULL REFERENCES registry_entry_versions(id) ON DELETE CASCADE,
  assigned_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, tag)
);

CREATE INDEX registry_entries_kind_name_idx ON registry_entries(kind, name);
CREATE INDEX registry_entry_versions_entry_idx
  ON registry_entry_versions(entry_id, version_number DESC);
CREATE INDEX registry_entry_tags_tag_idx ON registry_entry_tags(tag);

-- +migrate down
DROP TABLE registry_entry_tags;
DROP TABLE registry_entry_versions;
DROP TABLE registry_entries;
