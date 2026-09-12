-- +migrate up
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

ALTER TABLE registry_entries
  ADD COLUMN project_id BIGINT REFERENCES projects(id) ON DELETE CASCADE,
  ADD COLUMN visibility TEXT NOT NULL DEFAULT 'project'
    CHECK (visibility IN ('project', 'private')),
  ADD COLUMN status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'archived')),
  ADD COLUMN archived_at TIMESTAMPTZ;

-- Shared default team/project for pre-existing data. On a fresh database every
-- statement below selects zero rows, so the migration is a no-op.
INSERT INTO teams (slug, name, is_personal, created_by)
SELECT 'default', 'Default', FALSE, u.id
FROM app_users u
ORDER BY u.id
LIMIT 1
ON CONFLICT (slug) DO NOTHING;

INSERT INTO team_members (team_id, user_id, role)
SELECT t.id, u.id, 'admin'
FROM teams t
CROSS JOIN app_users u
WHERE t.slug = 'default'
ON CONFLICT DO NOTHING;

INSERT INTO projects (team_id, slug, name, description, created_by)
SELECT t.id, 'default', 'Default', 'Shared project for pre-existing entries',
       t.created_by
FROM teams t
WHERE t.slug = 'default'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO project_members (project_id, user_id, role)
SELECT p.id, u.id, 'admin'
FROM projects p
CROSS JOIN app_users u
WHERE p.slug = 'default'
ON CONFLICT DO NOTHING;

UPDATE registry_entries
SET project_id = (SELECT id FROM projects WHERE slug = 'default')
WHERE project_id IS NULL;

ALTER TABLE registry_entries ALTER COLUMN project_id SET NOT NULL;

-- Rollback with entries duplicated across projects can violate this restored
-- unique key; it is intentional that only single-project data can roll back.
ALTER TABLE registry_entries DROP CONSTRAINT registry_entries_kind_name_key;
ALTER TABLE registry_entries
  ADD CONSTRAINT registry_entries_project_kind_name_key
  UNIQUE (project_id, kind, name);

-- Seed the tag catalogue from tags already in use; prod is protected.
INSERT INTO project_tags (project_id, name, protected, position)
SELECT DISTINCT e.project_id, t.tag, (t.tag IN ('prod', 'production')), 0
FROM registry_entry_tags t
JOIN registry_entries e ON e.id = t.entry_id
ON CONFLICT DO NOTHING;

CREATE INDEX registry_entries_project_idx
  ON registry_entries (project_id, updated_at DESC);
CREATE INDEX team_members_user_idx ON team_members (user_id);
CREATE INDEX project_members_user_idx ON project_members (user_id);

-- +migrate down
ALTER TABLE registry_entries DROP CONSTRAINT registry_entries_project_kind_name_key;
ALTER TABLE registry_entries
  ADD CONSTRAINT registry_entries_kind_name_key UNIQUE (kind, name);
ALTER TABLE registry_entries
  DROP COLUMN project_id,
  DROP COLUMN visibility,
  DROP COLUMN status,
  DROP COLUMN archived_at;
DROP TABLE project_tags;
DROP TABLE project_members;
DROP TABLE projects;
DROP TABLE team_members;
DROP TABLE teams;
