(** PostgreSQL through qb, as [App_effect] values: a connection pool, qb statements and
    builder queries run under the request deadline and reported as [Db] spans, scoped
    transactions, changesets, and readiness.

    Statements usually come from [qb-pg-parse queries], which names each one after its
    [-- name:] line; that name is the span's and the error's operation:

    {[
    Database.execute_first database
      (Queries.find_app_user_by_id ~id:(User_id.to_int64 id))
      ~decode:decode_account_row
    ]} *)

type t
(** A pool, or the one connection of a {!transaction} scope. *)

type connection = Caqti_lwt.connection

val connect_uri : ?statement_timeout_ms:int -> string -> (t, App_error.t) result
(** Connects to [database_url] and builds the pool. When [statement_timeout_ms] is
    [Some milliseconds], every new connection runs [SET statement_timeout = ms] before
    it is used, so PostgreSQL aborts any statement that runs longer. The aborted
    statement fails with SQLSTATE 57014, which maps to a [Timeout] infrastructure
    failure, making a statement timeout retryable by [App_effect.retry]. *)

val close : t -> unit Lwt.t
val pool_size : t -> int

(** {1 Statements} *)

val execute : t -> unit Qb.stmt -> unit App_effect.t
(** Runs a statement that returns no rows. *)

val fetch_all : t -> 'row Qb.stmt -> 'row list App_effect.t
(** Every row, undecoded: for rows whose conversion is total. *)

val execute_one :
  t ->
  'row Qb.stmt ->
  decode:('row -> ('value, App_error.t) result) ->
  'value App_effect.t
(** Exactly one row, decoded; none or several is a failure. Query failures are mapped
    before [decode] runs; decoding failures are returned unchanged. *)

val execute_first :
  t ->
  'row Qb.stmt ->
  decode:('row -> ('value, App_error.t) result) ->
  'value option App_effect.t
(** Decodes the first row, or gives [None] on an empty result. Rows after the first are
    ignored, so use it only where at most one row is meaningful, such as a lookup by a
    unique key. *)

val execute_list :
  t ->
  'row Qb.stmt ->
  decode:('row -> ('value, App_error.t) result) ->
  'value list App_effect.t
(** Decodes every row in order, stopping at the first row [decode] rejects. *)

val run :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  'a App_effect.t
(** Anything else on one connection, such as a qb builder query ([Qb_lwt.all],
    [Qb_lwt.update_count], ...), reported as one [Db] span named [operation]. *)

(** {1 Changesets} *)

val insert_changeset : operation:string -> t -> 'r Qb.Changeset.t -> 'r App_effect.t
(** Inserts a [Qb.Changeset.for_insert] and returns the row as stored. A changeset with
    errors, or a refusal by a constraint it declared, fails with
    [App_error.Invalid_input], one error per field: the [422] the client shows next to
    its form fields. *)

val update_changeset :
  operation:string -> resource:string -> t -> 'r Qb.Changeset.t -> 'r App_effect.t
(** Updates the row of a [Qb.Changeset.for_update] and returns it as it now is, failing
    as {!insert_changeset} does, and with [App_error.Not_found resource] when the row is
    no longer there. *)

val invalid_input : 'r Qb.Changeset.t -> App_error.t
(** The changeset's errors as [App_error.Invalid_input]. *)

(** {1 Transactions} *)

val transaction : operation:string -> t -> (t -> 'a App_effect.t) -> 'a App_effect.t
(** Supplies a scoped database to repository constructors. All their queries use one
    connection and commit only when the callback succeeds. Nested scopes are rejected.
    Escaped handles fail after the scope closes. Do not close the scoped database or
    start detached work; its lifetime is the callback. *)

val with_transaction :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  'a App_effect.t
(** {!transaction} with the scope's connection handed to [execute], for several
    statements chained with [Lwt_result.Syntax]. *)

(** {1 Readiness} *)

val readiness : ?timeout:float -> ?attempts:int -> t -> unit App_effect.t
(** Validates one pooled connection; failures are [Unavailable] infrastructure failures
    under operation [database.readiness]. Each attempt is bounded by [timeout] seconds
    (default 2.0) and a transient failure is retried up to [attempts] total tries
    (default 2) with a short backoff, so a momentary database blip does not flap the
    probe and a hung connection cannot hang it. *)
