(** A notes API on PostgreSQL: orest-web endpoints, a qb table, changesets for writes,
    and [Orest_qb.Database] for the pool.

    Anyone may list and read notes; creating, changing and deleting one requires the
    bearer token the application was started with. A title must be unique: a duplicate
    is answered [422] naming [title], from the database's own constraint. *)

val endpoints : token:string -> Orest_qb.Database.t -> Orest_web.Endpoint.t list
(** Every notes endpoint. [token] is the one bearer token that may write. *)
