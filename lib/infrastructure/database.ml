module Runtime = Sqlc_ocaml_runtime_lwt

type connection = (module Caqti_lwt.CONNECTION)

type t =
  ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t

let database_error error =
  Repository_error.failure (Caqti_error.show error)

let map_result result = Result.map_error database_error result

let connect_uri database_url =
  Runtime.Pool.connect_uri database_url |> Result.map_error database_error

let connect_uri_exn database_url =
  match connect_uri database_url with
  | Ok database -> database
  | Error (Repository_error.Failure details) -> failwith details

let close = Caqti_lwt_unix.Pool.drain
let pool_size = Caqti_lwt_unix.Pool.size

let with_connection database operation =
  Runtime.Database.use database operation |> Lwt.map map_result

let with_transaction database operation =
  with_connection database (fun connection ->
      let module Connection = (val connection : Caqti_lwt.CONNECTION) in
      Connection.with_transaction (fun () -> operation connection))

let readiness database =
  let open Lwt.Syntax in
  let* result =
    Runtime.Database.use database (fun connection ->
        let module Connection =
          (val connection : Caqti_lwt.CONNECTION)
        in
        let+ valid = Connection.validate () in
        Ok valid)
  in
  match map_result result with
  | Ok true -> Lwt.return (Ok ())
  | Ok false ->
      Lwt.return
        (Error (Repository_error.failure "database connection is not ready"))
  | Error _ as error -> Lwt.return error
