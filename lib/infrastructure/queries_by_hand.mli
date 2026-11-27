(** The statements [qb-pg-parse] does not type, written with [Qb.Stmt.make] and typed by
    hand. Each uses a subquery: [EXISTS], or [IN] over a [UNION]. Their rows are
    {!Queries}' own records, so the repositories decode them like the generated ones.
    Their SQL is checked against the database by the integration tests, not at build
    time. *)

val list_registry_entries :
  project_id:int64 ->
  kind:string option ->
  tag:string option ->
  status:string option ->
  starred_by:int64 option ->
  query:string option ->
  entry_limit:int64 ->
  entry_offset:int64 ->
  Queries.create_registry_entry_row Qb.stmt
(** A page of a project's entries, ordered by kind and name; each [None] filter is left
    out. *)

val is_registry_entry_starred : entry_id:int64 -> user_id:int64 -> bool Qb.stmt

val list_project_users : project_id:int64 -> Queries.list_team_users_row Qb.stmt
(** Everyone who appears in a project: members, owners, watchers, comment authors and
    resolvers, version authors, and activity actors. *)
