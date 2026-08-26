module Runtime = Sqlc_ocaml_runtime_lwt

type connection = (module Caqti_lwt.CONNECTION)
type t = ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t

let map_result ~operation result =
  Result.map_error
    (fun error -> Postgres_error.to_app_error ~operation (error :> Caqti_error.t))
    result

let connect_uri database_url =
  Runtime.Pool.connect_uri database_url
  |> Result.map_error (fun error ->
      Postgres_error.to_app_error ~operation:"database.connect" (error :> Caqti_error.t))

let close = Caqti_lwt_unix.Pool.drain
let pool_size = Caqti_lwt_unix.Pool.size

let with_connection ~operation database execute =
  Runtime.Database.use database execute |> Lwt.map (map_result ~operation)

let execute : type params output cardinality.
    t ->
    (params, output, cardinality) Queries.query ->
    params ->
    (output, App_error.t) result Lwt.t =
 fun database query params ->
  match query with
  | Queries.One (operation, execute)
  | Queries.Many (operation, execute)
  | Queries.Exec (operation, execute)
  | Queries.Exec_rows (operation, execute) ->
      with_connection ~operation database (fun connection -> execute connection params)

let execute_one database query params ~decode =
  let open Lwt_result.Syntax in
  let* row = execute database query params in
  decode row |> Lwt.return

let execute_first database query params ~decode =
  let open Lwt_result.Syntax in
  let* rows = execute database query params in
  Stored_value.map_first decode rows |> Lwt.return

let execute_list database query params ~decode =
  let open Lwt_result.Syntax in
  let* rows = execute database query params in
  Stored_value.map_list decode rows |> Lwt.return

let with_transaction ~operation database execute =
  with_connection ~operation database (fun connection ->
      let module Connection = (val connection : Caqti_lwt.CONNECTION) in
      Connection.with_transaction (fun () -> execute connection))

let readiness database =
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
