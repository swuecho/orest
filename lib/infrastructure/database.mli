(** The project's PostgreSQL access: {!Postgres_database.Make} applied to the
    sqlc-generated {!Queries}. *)

include
  Postgres_database.S
    with type ('params, 'result, 'cardinality) query =
      ('params, 'result, 'cardinality) Queries.query
     and type one = Queries.one
     and type many = Queries.many
