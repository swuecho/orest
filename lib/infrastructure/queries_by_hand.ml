let entry_row : Queries.create_registry_entry_row Qb.Stmt.row =
  Qb.Stmt.(
    let+ id = ret Qb.int64
    and+ project_id = ret Qb.int64
    and+ kind = ret Qb.text
    and+ name = ret Qb.text
    and+ description = ret (Qb.nullable Qb.text)
    and+ visibility = ret Qb.text
    and+ status = ret Qb.text
    and+ archived_at = ret (Qb.nullable Qb.ptime)
    and+ created_by = ret Qb.int64
    and+ created_at = ret Qb.ptime
    and+ updated_at = ret Qb.ptime in
    ({
       id;
       project_id;
       kind;
       name;
       description;
       visibility;
       status;
       archived_at;
       created_by;
       created_at;
       updated_at;
     }
      : Queries.create_registry_entry_row))

let list_registry_entries ~project_id ~kind ~tag ~status ~starred_by ~query ~entry_limit
    ~entry_offset =
  Qb.Stmt.make ~name:"list_registry_entries"
    {sql|SELECT e.id, e.project_id, e.kind, e.name, e.description, e.visibility,
       e.status, e.archived_at, e.created_by, e.created_at, e.updated_at
FROM registry_entries e
WHERE e.project_id = $1
  AND ($2::text IS NULL OR e.kind = $2)
  AND ($3::text IS NULL OR EXISTS (
        SELECT 1 FROM registry_entry_tags t WHERE t.entry_id = e.id AND t.tag = $3))
  AND ($4::text IS NULL OR e.status = $4)
  AND ($5::bigint IS NULL OR EXISTS (
        SELECT 1 FROM registry_entry_stars s
        WHERE s.entry_id = e.id AND s.user_id = $5))
  AND ($6::text IS NULL OR e.name ILIKE '%' || $6 || '%')
ORDER BY e.kind, e.name
LIMIT $7 OFFSET $8|sql}
    Qb.Stmt.
      [
        arg Qb.int64 project_id;
        arg (Qb.nullable Qb.text) kind;
        arg (Qb.nullable Qb.text) tag;
        arg (Qb.nullable Qb.text) status;
        arg (Qb.nullable Qb.int64) starred_by;
        arg (Qb.nullable Qb.text) query;
        arg Qb.int64 entry_limit;
        arg Qb.int64 entry_offset;
      ]
    entry_row

let is_registry_entry_starred ~entry_id ~user_id =
  Qb.Stmt.make ~name:"is_registry_entry_starred"
    {sql|SELECT EXISTS (
  SELECT 1 FROM registry_entry_stars WHERE entry_id = $1 AND user_id = $2
) AS starred|sql}
    Qb.Stmt.[ arg Qb.int64 entry_id; arg Qb.int64 user_id ]
    (Qb.Stmt.ret Qb.bool)

let list_project_users ~project_id =
  Qb.Stmt.make ~name:"list_project_users"
    {sql|SELECT DISTINCT u.id, u.username, u.email, u.image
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
ORDER BY u.username|sql}
    Qb.Stmt.[ arg Qb.int64 project_id ]
    Qb.Stmt.(
      let+ id = ret Qb.int64
      and+ username = ret Qb.text
      and+ email = ret Qb.text
      and+ image = ret (Qb.nullable Qb.text) in
      ({ id; username; email; image } : Queries.list_team_users_row))
