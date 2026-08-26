(** Shared PostgreSQL connection-pool and transaction infrastructure. *)

type t
type connection = (module Caqti_lwt.CONNECTION)

val connect_uri : string -> (t, App_error.t) result
val close : t -> unit Lwt.t
val pool_size : t -> int

val with_connection :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, App_error.t) result Lwt.t

val execute :
  t ->
  string * (connection -> 'params -> ('result, Caqti_error.t) result Lwt.t) ->
  'params ->
  ('result, App_error.t) result Lwt.t

val execute_one :
  t ->
  string * (connection -> 'params -> ('row, Caqti_error.t) result Lwt.t) ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value, App_error.t) result Lwt.t
(** [execute_one database query params ~decode] executes a query whose generated
    contract returns exactly one row, then decodes that row.

    Query failures are mapped before [decode] runs, and decoding failures are returned
    unchanged. Unlike [execute_first], this helper has no empty-result case: cardinality
    is enforced by the generated query contract. Use plain [execute] with
    [Lwt_result.map] when conversion is total. *)

val execute_first :
  t ->
  string * (connection -> 'params -> ('row list, Caqti_error.t) result Lwt.t) ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value option, App_error.t) result Lwt.t
(** [execute_first database query params ~decode] executes a query that returns zero or
    more rows, decodes only its first row, and returns [None] when the query returns no
    rows.

    Query failures are converted to [App_error.t] by [execute] before [decode] runs. A
    decoding failure is returned unchanged. Rows after the first are deliberately
    ignored; callers should therefore use this helper only when the query contract
    allows at most one meaningful row, such as lookup by a primary key or unique field.

    [decode] is intended for persistence-boundary validation such as converting stored
    strings into opaque domain values. Use plain [execute] followed by [Lwt_result.map]
    when row conversion is total and cannot fail. *)

val execute_list :
  t ->
  string * (connection -> 'params -> ('row list, Caqti_error.t) result Lwt.t) ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value list, App_error.t) result Lwt.t
(** [execute_list database query params ~decode] executes a list query and decodes every
    returned row in order.

    The helper is fail-fast. It stops at the first row rejected by [decode] and returns
    that [App_error.t]. An empty query result becomes [Ok []]. Database errors are
    mapped by [execute], while stored-value decoding errors retain the operation and
    field diagnostics supplied by the decoder.

    This helper owns a connection for one query only. Multi-query workflows, consistent
    row-and-count reads, and transactions must continue to use [with_connection] or
    [with_transaction]. *)

val with_transaction :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, App_error.t) result Lwt.t

val readiness : t -> (unit, App_error.t) result Lwt.t
