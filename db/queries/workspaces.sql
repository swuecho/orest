-- Teams, projects, their members and roles, and project tags.

-- name: CreateTeam :one
INSERT INTO teams (slug, name, is_personal, created_by)
VALUES ($1, $2, $3, $4)
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: GetTeamById :many
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE id = $1;

-- name: GetTeamBySlug :many
SELECT id, slug, name, is_personal, created_by, created_at
FROM teams
WHERE slug = $1;

-- name: ListTeamsForUser :many
SELECT t.id, t.slug, t.name, t.is_personal, t.created_by, t.created_at
FROM teams t
JOIN team_members m ON m.team_id = t.id
WHERE m.user_id = $1
ORDER BY t.name;

-- name: UpdateTeam :many
UPDATE teams
SET name = $1
WHERE id = $2
RETURNING id, slug, name, is_personal, created_by, created_at;

-- name: DeleteTeam :exec
DELETE FROM teams WHERE id = $1;

-- name: AddTeamMember :exec
INSERT INTO team_members (team_id, user_id, role)
VALUES ($1, $2, $3)
ON CONFLICT (team_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: RemoveTeamMember :exec
DELETE FROM team_members WHERE team_id = $1 AND user_id = $2;

-- name: ListTeamMembers :many
SELECT team_id, user_id, role, created_at
FROM team_members
WHERE team_id = $1
ORDER BY created_at;

-- name: GetTeamRole :many
SELECT role FROM team_members WHERE team_id = $1 AND user_id = $2;

-- name: CreateProject :one
INSERT INTO projects (team_id, slug, name, description, created_by)
VALUES ($1, $2, $3, $4, $5)
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: GetProjectById :many
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE id = $1;

-- name: GetProjectBySlug :many
SELECT id, team_id, slug, name, description, settings, created_by, created_at,
       archived_at
FROM projects
WHERE slug = $1;

-- name: ListProjectsForUser :many
SELECT p.id, p.team_id, p.slug, p.name, p.description, p.settings, p.created_by,
       p.created_at, p.archived_at
FROM projects p
LEFT JOIN team_members tm ON tm.team_id = p.team_id AND tm.user_id = $1
LEFT JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = $1
WHERE tm.user_id = $1 OR pm.user_id = $1
ORDER BY p.name;

-- name: UpdateProject :many
UPDATE projects
SET name = $1,
    description = $2
WHERE id = $3
RETURNING id, team_id, slug, name, description, settings, created_by,
          created_at, archived_at;

-- name: DeleteProject :exec
DELETE FROM projects WHERE id = $1;

-- name: AddProjectMember :exec
INSERT INTO project_members (project_id, user_id, role)
VALUES ($1, $2, $3)
ON CONFLICT (project_id, user_id) DO UPDATE SET role = EXCLUDED.role;

-- name: RemoveProjectMember :exec
DELETE FROM project_members WHERE project_id = $1 AND user_id = $2;

-- name: ListProjectMembers :many
SELECT project_id, user_id, role, created_at
FROM project_members
WHERE project_id = $1
ORDER BY created_at;

-- name: GetProjectRole :many
SELECT role FROM project_members WHERE project_id = $1 AND user_id = $2;

-- name: ListTeamUsers :many
SELECT u.id, u.username, u.email, u.image
FROM app_users u
JOIN team_members tm ON tm.user_id = u.id
WHERE tm.team_id = $1
ORDER BY u.username;

-- name: ListProjectUsers :many
SELECT DISTINCT u.id, u.username, u.email, u.image
FROM app_users u
WHERE u.id IN (
  SELECT pm.user_id FROM project_members pm WHERE pm.project_id = $1
  UNION
  SELECT o.user_id FROM registry_entry_owners o
    JOIN registry_entries e ON e.id = o.entry_id WHERE e.project_id = $1
  UNION
  SELECT w.user_id FROM registry_entry_watchers w
    JOIN registry_entries e ON e.id = w.entry_id WHERE e.project_id = $1
  UNION
  SELECT c.author_id FROM registry_entry_comments c
    JOIN registry_entries e ON e.id = c.entry_id WHERE e.project_id = $1
  UNION
  SELECT v.author_id FROM registry_entry_versions v
    JOIN registry_entries e ON e.id = v.entry_id WHERE e.project_id = $1
  UNION
  SELECT a.actor_id FROM registry_activity a
    WHERE a.project_id = $1 AND a.actor_id IS NOT NULL
  UNION
  SELECT c.resolved_by FROM registry_entry_comments c
    JOIN registry_entries e ON e.id = c.entry_id
    WHERE e.project_id = $1 AND c.resolved_by IS NOT NULL
)
ORDER BY u.username;

-- name: UpsertProjectTag :exec
INSERT INTO project_tags
  (project_id, name, display_name, color, protected, position, created_by)
VALUES ($1, $2, $3, $4, $5, $6, $7)
ON CONFLICT (project_id, name)
DO UPDATE SET display_name = EXCLUDED.display_name,
              color = EXCLUDED.color,
              protected = EXCLUDED.protected,
              position = EXCLUDED.position;

-- name: ListProjectTags :many
SELECT project_id, name, display_name, color, protected, position, created_by,
       created_at
FROM project_tags
WHERE project_id = $1
ORDER BY position, name;

-- name: DeleteProjectTag :exec
DELETE FROM project_tags WHERE project_id = $1 AND name = $2;
