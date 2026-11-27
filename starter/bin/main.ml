(* The composition root: connect to PostgreSQL, build the endpoints, and serve them.
   [Server.run] adds the standard middleware (request ids, logging, CORS, body limit,
   security headers), serves the OpenAPI document at /openapi.json and a viewer at
   /docs, and drains in-flight requests on SIGINT or SIGTERM; the pool is drained
   after it. Apply the migrations first: `qb-migrate up -m starter/db/migrations`. *)

open Orest_web_runtime

let () =
  let token = Option.value (Sys.getenv_opt "NOTES_TOKEN") ~default:"dev-token" in
  let port =
    Option.bind (Sys.getenv_opt "PORT") int_of_string_opt |> Option.value ~default:8080
  in
  let database_url =
    Option.value
      (Sys.getenv_opt "DATABASE_URL")
      ~default:"postgresql://orest:orest@localhost:5439/orest"
  in
  match Orest_qb.Database.connect_uri database_url with
  | Error error ->
      prerr_endline (Orest_web.Error_policy.error_message error);
      exit 2
  | Ok database ->
      let settings = { Server_settings.default with interface = "127.0.0.1"; port } in
      Lwt_main.run
        (Lwt.finalize
           (fun () ->
             Server.run ~title:"Notes API" settings
               (Starter_app.Notes.endpoints ~token database))
           (fun () -> Orest_qb.Database.close database))
