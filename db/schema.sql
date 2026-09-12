CREATE TABLE todos (
  id BIGSERIAL PRIMARY KEY,
  title TEXT NOT NULL,
  completed BOOLEAN NOT NULL DEFAULT false,
  todo_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE app_users (
  id BIGSERIAL PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  username TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  bio TEXT,
  image TEXT
);

CREATE TABLE follows (
  follower_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  followed_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  PRIMARY KEY (follower_id, followed_id),
  CHECK (follower_id <> followed_id)
);

CREATE TABLE articles (
  id BIGSERIAL PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  body TEXT NOT NULL,
  author_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE article_tags (
  article_id BIGINT NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
  tag TEXT NOT NULL,
  PRIMARY KEY (article_id, tag)
);

CREATE TABLE favorites (
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  article_id BIGINT NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
  PRIMARY KEY (user_id, article_id)
);

CREATE TABLE comments (
  id BIGSERIAL PRIMARY KEY,
  article_id BIGINT NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
  author_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX articles_author_id_idx ON articles(author_id);
CREATE INDEX articles_created_at_idx ON articles(created_at DESC);
CREATE INDEX comments_article_id_idx ON comments(article_id);
CREATE INDEX follows_followed_id_idx ON follows(followed_id);
CREATE INDEX favorites_article_id_idx ON favorites(article_id);

CREATE TABLE teams (
  id BIGSERIAL PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  is_personal BOOLEAN NOT NULL DEFAULT FALSE,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE team_members (
  team_id BIGINT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (team_id, user_id)
);

CREATE TABLE projects (
  id BIGSERIAL PRIMARY KEY,
  team_id BIGINT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT,
  settings JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  archived_at TIMESTAMPTZ
);

CREATE TABLE project_members (
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, user_id)
);

CREATE TABLE project_tags (
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  display_name TEXT,
  color TEXT,
  protected BOOLEAN NOT NULL DEFAULT FALSE,
  position INTEGER NOT NULL DEFAULT 0,
  created_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, name)
);

CREATE TABLE registry_entries (
  id BIGSERIAL PRIMARY KEY,
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('config', 'template', 'prompt')),
  name TEXT NOT NULL,
  description TEXT,
  visibility TEXT NOT NULL DEFAULT 'project'
    CHECK (visibility IN ('project', 'private')),
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'archived')),
  archived_at TIMESTAMPTZ,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (project_id, kind, name)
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
CREATE INDEX registry_entries_project_idx
  ON registry_entries(project_id, updated_at DESC);
CREATE INDEX team_members_user_idx ON team_members(user_id);
CREATE INDEX project_members_user_idx ON project_members(user_id);
CREATE INDEX registry_entry_versions_entry_idx
  ON registry_entry_versions(entry_id, version_number DESC);
CREATE INDEX registry_entry_tags_tag_idx ON registry_entry_tags(tag);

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
