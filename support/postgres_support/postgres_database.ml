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

  val connect_uri : string -> (t, App_error.t) result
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

  val readiness : ?timeout:float -> ?attempts:int -> t -> unit App_effect.t
end

module Make (Queries : QUERIES) = struct
  type ('params, 'result, 'cardinality) query =
    ('params, 'result, 'cardinality) Queries.query

  type one = Queries.one
  type many = Queries.many
  type connection = (module Caqti_lwt.CONNECTION)
  type t = ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t

  let map_result ~operation result =
    Result.map_error
      (fun error -> Postgres_error.to_app_error ~operation (error :> Caqti_error.t))
      result

  let connect_uri database_url =
    Runtime.Pool.connect_uri database_url
    |> Result.map_error (fun error ->
        Postgres_error.to_app_error ~operation:"database.connect"
          (error :> Caqti_error.t))

  let close = Caqti_lwt_unix.Pool.drain
  let pool_size = Caqti_lwt_unix.Pool.size

  let with_connection ~operation database execute =
    Runtime.Database.use database execute |> Lwt.map (map_result ~operation)

  let execute : type params output cardinality.
      t -> (params, output, cardinality) query -> params -> output App_effect.t =
   fun database query params ->
    match query with
    | Queries.One (operation, execute)
    | Queries.Many (operation, execute)
    | Queries.Exec (operation, execute) ->
        with_connection ~operation database (fun connection ->
            execute connection params)
    | Queries.Exec_rows (_operation, _execute) ->
        (* The generated descriptor widens the error type with [`Unsupported], which
           the Caqti pool cannot carry; this application uses no [:execrows]
           queries. *)
        App_effect.fail
          (App_error.infrastructure_failure ~component:"postgresql"
             ~operation:"database.execute" ~kind:App_error.Unexpected
             ~diagnostic:":execrows queries are not supported by this runtime")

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

  let with_transaction ~operation database execute =
    with_connection ~operation database (fun connection ->
        let module Connection = (val connection : Caqti_lwt.CONNECTION) in
        Connection.with_transaction (fun () -> execute connection))

  let readiness_once database =
    let open Lwt.Syntax in
    let* result =
      Runtime.Database.use database (fun connection ->
          let module Connection = (val connection : Caqti_lwt.CONNECTION) in
          let+ valid = Connection.validate () in
          Ok valid)
    in
    match map_result ~operation:"database.readiness" result with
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
