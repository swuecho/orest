module Runtime = Sqlc_ocaml_runtime_lwt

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

  val execute_first :
    t ->
    ('params, 'row list, many) query ->
    'params ->
    decode:('row -> ('value, App_error.t) result) ->
    'value option App_effect.t

  val execute_list :
    t ->
    ('params, 'row list, many) query ->
    'params ->
    decode:('row -> ('value, App_error.t) result) ->
    'value list App_effect.t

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
end

module Make (Queries : QUERIES) = struct
  type ('params, 'result, 'cardinality) query =
    ('params, 'result, 'cardinality) Queries.query

  type one = Queries.one
  type many = Queries.many
  type connection = (module Caqti_lwt.CONNECTION)
  type pool = ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t
  type session = { connection : connection; mutable active : bool; lock : Lwt_mutex.t }
  type t = Pool of pool | Scoped of session

  let map_result ~operation result =
    Result.map_error
      (fun error -> Postgres_error.to_app_error ~operation (error :> Caqti_error.t))
      result

  (* A per-connection [statement_timeout] bounds every statement server-side: PostgreSQL
     aborts the query and returns SQLSTATE 57014, which {!Postgres_error} classifies as
     [Timeout]. Setting it on the session is safer than cancelling a client promise,
     which can leave a pooled connection in an unknown state. *)
  let statement_timeout_request milliseconds =
    let open Caqti_request.Infix in
    (Caqti_type.unit -->. Caqti_type.unit)
    @:- Printf.sprintf "SET statement_timeout = %d" milliseconds

  let post_connect_set_statement_timeout milliseconds
      (module Connection : Caqti_lwt.CONNECTION) =
    Connection.exec (statement_timeout_request milliseconds) ()
    |> Lwt.map (function Ok () -> Ok () | Error error -> Error (`Post_connect error))

  let connect_uri ?statement_timeout_ms database_url =
    let uri = Uri.of_string database_url in
    let result =
      match statement_timeout_ms with
      | None -> Runtime.Pool.connect uri
      | Some milliseconds ->
          Runtime.Pool.connect
            ~post_connect:(post_connect_set_statement_timeout milliseconds)
            uri
    in
    Result.map (fun pool -> Pool pool) result
    |> Result.map_error (fun error ->
        Postgres_error.to_app_error ~operation:"database.connect"
          (error :> Caqti_error.t))

  let close = function
    | Pool pool -> Caqti_lwt_unix.Pool.drain pool
    | Scoped _ -> invalid_arg "Database.close: a transaction does not own the pool"

  let pool_size = function
    | Pool pool -> Caqti_lwt_unix.Pool.size pool
    | Scoped session -> if session.active then 1 else 0

  let scope_error operation diagnostic =
    App_error.infrastructure_failure ~component:"postgresql" ~operation
      ~kind:App_error.Unexpected ~diagnostic

  let with_connection ~operation database execute =
    match database with
    | Pool pool -> Runtime.Database.use pool execute |> Lwt.map (map_result ~operation)
    | Scoped session ->
        Lwt_mutex.with_lock session.lock (fun () ->
            if session.active then
              execute session.connection |> Lwt.map (map_result ~operation)
            else App_effect.fail (scope_error operation "transaction scope is closed"))

  (* Every statement runs under the request's remaining deadline: a query started after
     the budget is spent fails at once, and one that outlives it is cancelled, which the
     pool answers by releasing the connection. With no deadline this is the identity. A
     finished statement is reported as a [Db] span carrying its SQL-declared operation
     name. *)
  let outcome_of_error = function
    | App_error.Infrastructure_failure failure ->
        `Error (App_error.infrastructure_kind_name failure.kind)
    | App_error.Invalid_input _ -> `Error "invalid_input"
    | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials
      ->
        `Error "unauthorized"
    | App_error.Forbidden _ -> `Error "forbidden"
    | App_error.Conflict _ -> `Error "conflict"
    | App_error.Not_found _ -> `Error "not_found"
    | App_error.Method_not_allowed _ -> `Error "method_not_allowed"
    | App_error.Too_many_requests -> `Error "too_many_requests"
    | App_error.Application_error { name; _ } -> `Error name

  let execute : type params output cardinality.
      t -> (params, output, cardinality) query -> params -> output App_effect.t =
   fun database query params ->
    let operation, computation =
      match query with
      | Queries.One (operation, execute)
      | Queries.Many (operation, execute)
      | Queries.Exec (operation, execute) ->
          ( operation,
            with_connection ~operation database (fun connection ->
                execute connection params) )
      | Queries.Exec_rows (_operation, _execute) ->
          (* The generated descriptor widens the error type with [`Unsupported], which
             the Caqti pool cannot carry; this application uses no [:execrows]
             queries. *)
          ( "database.execute",
            App_effect.fail
              (App_error.infrastructure_failure ~component:"postgresql"
                 ~operation:"database.execute" ~kind:App_error.Unexpected
                 ~diagnostic:":execrows queries are not supported by this runtime") )
    in
    let span =
      App_telemetry.start ~kind:App_telemetry.Db ~name:("db " ^ operation)
        ~attributes:[ ("db.operation", operation); ("db.system", "postgresql") ]
    in
    Lwt.map
      (fun result ->
        App_telemetry.finish span
          (match result with Ok _ -> `Ok | Error error -> outcome_of_error error);
        result)
      (App_effect.within_deadline computation)

  let execute_one database query params ~decode =
    let open App_effect.Syntax in
    let* row = execute database query params in
    decode row |> Lwt.return

  let execute_first database query params ~decode =
    let open App_effect.Syntax in
    let* rows = execute database query params in
    Stored_value.map_first decode rows |> Lwt.return

  let execute_list database query params ~decode =
    let open App_effect.Syntax in
    let* rows = execute database query params in
    Stored_value.map_list decode rows |> Lwt.return

  let transaction ~operation database execute =
    match database with
    | Scoped _ ->
        App_effect.fail
          (scope_error operation "nested transaction scopes are not supported")
    | Pool pool ->
        let computation =
          Runtime.Database.use pool (fun connection ->
              let module Connection = (val connection : Caqti_lwt.CONNECTION) in
              let session = { connection; active = true; lock = Lwt_mutex.create () } in
              let action f () = f () |> Lwt.map (map_result ~operation) in
              let rollback () =
                let open Lwt.Syntax in
                Lwt.catch
                  (fun () ->
                    let* result = action Connection.rollback () in
                    match result with
                    | Ok () -> Lwt.return result
                    | Error _ ->
                        let+ () = Connection.disconnect () in
                        result)
                  (fun exn ->
                    let* () = Connection.disconnect () in
                    Lwt.fail exn)
              in
              Lwt.map
                (fun result -> Ok result)
                (Transaction_scope.run ~start:(action Connection.start)
                   ~commit:(action Connection.commit) ~rollback (fun () ->
                     Lwt.finalize
                       (fun () -> execute (Scoped session))
                       (fun () ->
                         session.active <- false;
                         Lwt_mutex.with_lock session.lock (fun () -> Lwt.return_unit)))))
        in
        App_effect.within_deadline
          (Lwt.map
             (fun result ->
               match map_result ~operation result with
               | Error error -> Error error
               | Ok result -> result)
             computation)

  let with_transaction ~operation database execute =
    transaction ~operation database (fun scoped ->
        with_connection ~operation scoped execute)

  let readiness_once database =
    let open Lwt.Syntax in
    let* result =
      with_connection ~operation:"database.readiness" database (fun connection ->
          let module Connection = (val connection : Caqti_lwt.CONNECTION) in
          let+ valid = Connection.validate () in
          Ok valid)
    in
    match result with
    | Ok true -> Lwt.return (Ok ())
    | Ok false ->
        Lwt.return
          (Error
             (App_error.infrastructure_failure ~component:"postgresql"
                ~operation:"database.readiness" ~kind:App_error.Unavailable
                ~diagnostic:"database connection validation returned false"))
    | Error _ as error -> Lwt.return error

  (* A readiness probe is a read, so retrying it is safe. Bounding each attempt keeps a
     hung connection from hanging the probe; the pool handles the cancellation of a
     pooled connection. *)
  let readiness ?(timeout = 2.0) ?(attempts = 2) database =
    let attempt () = App_effect.timeout timeout (readiness_once database) in
    App_effect.retry
      ~schedule:
        (App_effect.schedule ~attempts ~initial_delay:0.05 ~backoff:2.0 ~max_delay:0.5
           ())
      attempt
end
