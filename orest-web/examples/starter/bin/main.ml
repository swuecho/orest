(* The composition root: build the endpoints and serve them. [Server.run] adds the
   standard middleware (request ids, logging, CORS, body limit, security headers),
   serves the OpenAPI document at /openapi.json and a viewer at /docs, and drains
   in-flight requests on SIGINT or SIGTERM. *)

open Orest_web_runtime

let () =
  let token = Option.value (Sys.getenv_opt "NOTES_TOKEN") ~default:"dev-token" in
  let port =
    Option.bind (Sys.getenv_opt "PORT") int_of_string_opt |> Option.value ~default:8080
  in
  let settings = { Server_settings.default with interface = "127.0.0.1"; port } in
  Lwt_main.run
    (Server.run ~title:"Notes API" settings
       (Starter.Notes.endpoints ~token (Starter.Notes.create_store ())))
