(** PostgreSQL connection pooling, typed query execution, transactions, and readiness,
    independent of any particular sqlc-generated query set.

    sqlc-gen-ocaml emits the query GADT into each project's generated module. {!Make}
    takes that module, so the helpers below are typed against the project's own
    cardinalities while their implementation lives here:

    {[
    (* lib/infrastructure/database.ml *)

    include Postgres_database.Make (Queries)
    ]} *)

(** The shape sqlc-gen-ocaml generates: one constructor per query cardinality, each
    carrying the operation label and the Caqti execution function. *)
module type QUERIES = sig
  type one
  type many
  type exec
  type exec_rows

  type ('params, 'result, 'cardinality) query =
    | One :
        (string
        * ((module Caqti_lwt.CONNECTION) ->
          'params ->
          ('result, Caqti_error.t) result Lwt.t))
        -> ('params, 'result, one) query
    | Many :
        (string
        * ((module Caqti_lwt.CONNECTION) ->
          'params ->
          ('result, Caqti_error.t) result Lwt.t))
        -> ('params, 'result, many) query
    | Exec :
        (string
        * ((module Caqti_lwt.CONNECTION) ->
          'params ->
          ('result, Caqti_error.t) result Lwt.t))
        -> ('params, 'result, exec) query
    | Exec_rows :
        (string
        * ((module Caqti_lwt.CONNECTION) ->
          'params ->
          ('result, [ Caqti_error.t | `Unsupported ]) result Lwt.t))
        -> ('params, 'result, exec_rows) query
end

module type S = sig
  type t
  type connection = (module Caqti_lwt.CONNECTION)
  type ('params, 'result, 'cardinality) query
  type one
  type many

  val connect_uri : ?statement_timeout_ms:int -> string -> (t, App_error.t) result
  (** Connects to [database_url] and builds the pool. When [statement_timeout_ms] is
      [Some milliseconds], every new connection runs [SET statement_timeout = ms] before
      it is used, so PostgreSQL aborts any statement that runs longer. The aborted
      statement fails with SQLSTATE 57014, which maps to a [Timeout] infrastructure
      failure, making a statement timeout retryable by {!App_effect.retry}. *)

  val close : t -> unit Lwt.t
  val pool_size : t -> int

  val with_connection :
    operation:string ->
    t ->
    (connection -> ('a, Caqti_error.t) result Lwt.t) ->
    'a App_effect.t

  val execute :
    t -> ('params, 'result, 'cardinality) query -> 'params -> 'result App_effect.t

  val execute_one :
    t ->
    ('params, 'row, one) query ->
    'params ->
    decode:('row -> ('value, App_error.t) result) ->
    'value App_effect.t
  (** Executes a query whose generated contract returns exactly one row, then decodes
      it. Query failures are mapped before [decode] runs; decoding failures are returned
      unchanged. Use plain [execute] with [App_effect.map] when conversion is total. *)

  val execute_first :
    t ->
    ('params, 'row list, many) query ->
    'params ->
    decode:('row -> ('value, App_error.t) result) ->
    'value option App_effect.t
  (** Executes a query returning zero or more rows, decodes only the first, and returns
      [None] on an empty result. Rows after the first are ignored, so use it only where
      the contract allows at most one meaningful row, such as lookup by a unique key. *)

  val execute_list :
    t ->
    ('params, 'row list, many) query ->
    'params ->
    decode:('row -> ('value, App_error.t) result) ->
    'value list App_effect.t
  (** Executes a list query and decodes every row in order, stopping at the first row
      [decode] rejects. An empty result is [Ok []]. *)

  val with_transaction :
    operation:string ->
    t ->
    (connection -> ('a, Caqti_error.t) result Lwt.t) ->
    'a App_effect.t

  val transaction : operation:string -> t -> (t -> 'a App_effect.t) -> 'a App_effect.t
  (** Supplies a scoped database to repository constructors. All their queries use one
      connection and commit only when the callback succeeds. Nested scopes are rejected.
      Escaped handles fail after the scope closes. Do not close the scoped database or
      start detached work; its lifetime is the callback. *)

  val readiness : ?timeout:float -> ?attempts:int -> t -> unit App_effect.t
  (** Validates one pooled connection; failures are [Unavailable] infrastructure
      failures under operation [database.readiness]. Each attempt is bounded by
      [timeout] seconds (default 2.0) and a transient failure is retried up to
      [attempts] total tries (default 2) with a short backoff, so a momentary database
      blip does not flap the probe and a hung connection cannot hang it. *)
end

module Make (Queries : QUERIES) :
  S
    with type ('params, 'result, 'cardinality) query =
      ('params, 'result, 'cardinality) Queries.query
     and type one = Queries.one
     and type many = Queries.many
