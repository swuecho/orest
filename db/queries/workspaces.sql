-- Teams, projects, their members and roles, and project tags. list_project_users
-- unions several subqueries, which qb-pg-parse doesn't type: it is written by hand
-- in lib/infrastructure/queries_by_hand.ml.

-- name: create_team
INSERT INTO teams (slug, name, is_personal, created_by)
VALUES (:slug, :name, :is_personal, :created_by)
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: get_team_by_id
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE id = :id;

-- name: get_team_by_slug
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE slug = :slug;

-- name: list_teams_for_user
SELECT t.id, t.slug, t.name, t.is_personal, t.created_by, t.created_at
FROM teams t
JOIN team_members m ON m.team_id = t.id
WHERE m.user_id = :user_id
ORDER BY t.name;

-- name: update_team
UPDATE teams
SET name = :name
WHERE id = :id
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: delete_team
DELETE FROM teams WHERE id = :id;

-- name: add_team_member
INSERT INTO team_members (team_id, user_id, role)
VALUES (:team_id, :user_id, :role)
ON CONFLICT (team_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: remove_team_member
DELETE FROM team_members WHERE team_id = :team_id AND user_id = :user_id;

-- name: list_team_members
SELECT team_id, user_id, role, created_at
FROM team_members
WHERE team_id = :team_id
ORDER BY created_at;

-- name: get_team_role
SELECT role FROM team_members WHERE team_id = :team_id AND user_id = :user_id;

-- name: create_project
INSERT INTO projects (team_id, slug, name, description, created_by)
VALUES (:team_id, :slug, :name, :description?, :created_by)
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: get_project_by_id
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE id = :id;

-- name: get_project_by_slug
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE slug = :slug;

-- name: list_projects_for_user
SELECT p.id, p.team_id, p.slug, p.name, p.description, p.settings, p.created_by,
       p.created_at, p.archived_at
FROM projects p
LEFT JOIN team_members tm ON tm.team_id = p.team_id AND tm.user_id = :user_id
LEFT JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = :user_id
WHERE tm.user_id = :user_id OR pm.user_id = :user_id
ORDER BY p.name;

-- name: update_project
UPDATE projects
SET name = :name,
    description = :description?
WHERE id = :id
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: delete_project
DELETE FROM projects WHERE id = :id;

-- name: add_project_member
INSERT INTO project_members (project_id, user_id, role)
VALUES (:project_id, :user_id, :role)
ON CONFLICT (project_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: remove_project_member
DELETE FROM project_members WHERE project_id = :project_id AND user_id = :user_id;

-- name: list_project_members
SELECT project_id, user_id, role, created_at
FROM project_members
WHERE project_id = :project_id
ORDER BY created_at;

-- name: get_project_role
SELECT role FROM project_members WHERE project_id = :project_id AND user_id = :user_id;

-- name: list_team_users
SELECT u.id, u.username, u.email, u.image
FROM app_users u
JOIN team_members tm ON tm.user_id = u.id
WHERE tm.team_id = :team_id
ORDER BY u.username;

-- name: upsert_project_tag
INSERT INTO project_tags
  (project_id, name, display_name, color, protected, position, created_by)
VALUES (:project_id, :name, :display_name?, :color?, :protected, :position, :created_by?)
ON CONFLICT (project_id, name)
DO UPDATE SET display_name = EXCLUDED.display_name,
              color = EXCLUDED.color,
              protected = EXCLUDED.protected,
              position = EXCLUDED.position;

-- name: list_project_tags
SELECT project_id, name, display_name, color, protected, position, created_by,
       created_at
FROM project_tags
WHERE project_id = :project_id
ORDER BY position, name;

-- name: delete_project_tag
DELETE FROM project_tags WHERE project_id = :project_id AND name = :name;
