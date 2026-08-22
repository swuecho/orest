module Runtime = Sqlc_ocaml_runtime_lwt

type pool =
  ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t

let database_error error =
  App_error.Repository_failure (Caqti_error.show error)

let map_result result = Result.map_error database_error result

let use pool operation =
  Runtime.Database.use pool operation |> Lwt.map map_result

let transaction operation database =
  let module Database = (val database : Caqti_lwt.CONNECTION) in
  Database.with_transaction (fun () -> operation database)
