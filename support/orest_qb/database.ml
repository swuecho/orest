type connection = Caqti_lwt.connection
type pool = (connection, Caqti_error.t) Caqti_lwt_unix.Pool.t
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
    | None -> Caqti_lwt_unix.connect_pool uri
    | Some milliseconds ->
        Caqti_lwt_unix.connect_pool
          ~post_connect:(post_connect_set_statement_timeout milliseconds)
          uri
  in
  Result.map (fun pool -> Pool pool) result
  |> Result.map_error (fun error ->
      Postgres_error.to_app_error ~operation:"database.connect" (error :> Caqti_error.t))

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
  | Pool pool -> Caqti_lwt_unix.Pool.use execute pool |> Lwt.map (map_result ~operation)
  | Scoped session ->
      Lwt_mutex.with_lock session.lock (fun () ->
          if session.active then
            execute session.connection |> Lwt.map (map_result ~operation)
          else App_effect.fail (scope_error operation "transaction scope is closed"))

let outcome_of_error = function
  | App_error.Infrastructure_failure failure ->
      `Error (App_error.infrastructure_kind_name failure.kind)
  | App_error.Invalid_input _ -> `Error "invalid_input"
  | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials ->
      `Error "unauthorized"
  | App_error.Forbidden _ -> `Error "forbidden"
  | App_error.Conflict _ -> `Error "conflict"
  | App_error.Not_found _ -> `Error "not_found"
  | App_error.Method_not_allowed _ -> `Error "method_not_allowed"
  | App_error.Too_many_requests -> `Error "too_many_requests"
  | App_error.Application_error { name; _ } -> `Error name

(* Every operation runs under the request's remaining deadline: one started after the
   budget is spent fails at once, and one that outlives it is cancelled, which the pool
   answers by releasing the connection. With no deadline this is the identity. A
   finished operation is reported as a [Db] span carrying its name. *)
let traced ~operation computation =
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

let run ~operation database execute =
  traced ~operation (with_connection ~operation database execute)

let operation_of stmt = Option.value (Qb.stmt_name stmt) ~default:"database.query"

let execute database stmt =
  run ~operation:(operation_of stmt) database (fun db -> Qb_lwt.execute db stmt)

let fetch_all database stmt =
  run ~operation:(operation_of stmt) database (fun db -> Qb_lwt.fetch_all db stmt)

let execute_one database stmt ~decode =
  let open App_effect.Syntax in
  let* row =
    run ~operation:(operation_of stmt) database (fun db -> Qb_lwt.fetch_one db stmt)
  in
  decode row |> Lwt.return

let first decode = function
  | [] -> Ok None
  | row :: _ -> Result.map Option.some (decode row)

let execute_first database stmt ~decode =
  let open App_effect.Syntax in
  let* rows = fetch_all database stmt in
  first decode rows |> Lwt.return

let execute_list database stmt ~decode =
  let open App_effect.Syntax in
  let* rows = fetch_all database stmt in
  Validation.traverse decode rows |> Lwt.return

(* ---------- changesets ---------- *)

let invalid_input cs =
  App_error.invalid_input
    (List.map
       (fun (e : Qb.Changeset.error) ->
         { App_error.field = e.field; message = e.message })
       (Qb.Changeset.errors cs))

(* [`Invalid] and [`Stale] are answers about the request; anything else is the
   database failing. *)
let changeset ~operation database write on_stale =
  let open Lwt.Syntax in
  let+ result =
    traced ~operation
      (with_connection ~operation database (fun db ->
           let+ result = write db in
           Ok result))
  in
  match result with
  | Error error -> Error error
  | Ok (Ok row) -> Ok row
  | Ok (Error (`Invalid cs)) -> Error (invalid_input cs)
  | Ok (Error `Stale) -> Error (on_stale ())
  | Ok (Error (#Caqti_error.call_or_retrieve as error)) ->
      Error (Postgres_error.to_app_error ~operation (error :> Caqti_error.t))

let insert_changeset ~operation database cs =
  changeset ~operation database
    (fun db ->
      Lwt.map
        (function
          | Ok row -> Ok row
          | Error (`Invalid _ as e) -> Error e
          | Error (#Caqti_error.call_or_retrieve as e) -> Error e)
        (Qb_lwt.insert_changeset db cs))
    (fun () -> scope_error operation "an insert has no stale row")

let update_changeset ~operation ~resource database cs =
  changeset ~operation database
    (fun db -> Qb_lwt.update_changeset db cs)
    (fun () -> App_error.Not_found resource)

(* ---------- transactions ---------- *)

let transaction ~operation database execute =
  match database with
  | Scoped _ ->
      App_effect.fail
        (scope_error operation "nested transaction scopes are not supported")
  | Pool pool ->
      let computation =
        Caqti_lwt_unix.Pool.use
          (fun connection ->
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
          pool
      in
      App_effect.within_deadline
        (Lwt.map
           (fun result ->
             match map_result ~operation result with
             | Error error -> Error error
             | Ok result -> result)
           computation)

let with_transaction ~operation database execute =
  transaction ~operation database (fun scoped -> run ~operation scoped execute)

(* ---------- readiness ---------- *)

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
      (App_effect.schedule ~attempts ~initial_delay:0.05 ~backoff:2.0 ~max_delay:0.5 ())
    attempt
