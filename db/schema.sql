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
