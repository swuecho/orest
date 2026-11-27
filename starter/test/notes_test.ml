(* The test drives the same handler [Server.run] serves, in process and without a
   socket, against a database of its own: created on the server DATABASE_URL names,
   built by the migrations, and dropped at exit. *)

open Orest_web_runtime
open Orest_web_testing

let server =
  Option.value
    (Sys.getenv_opt "DATABASE_URL")
    ~default:"postgresql://orest:orest@localhost:5439/orest"

let exec url sql =
  let open Caqti_request.Infix in
  let request = (Caqti_type.unit ->. Caqti_type.unit) ~oneshot:true sql in
  match
    Caqti_lwt_unix.with_connection (Uri.of_string url) (fun (module C) ->
        C.exec request ())
    |> Lwt_main.run
  with
  | Ok () -> ()
  | Error error -> failwith (Caqti_error.show error)

(* Every migration, split into statements; they hold no function bodies. *)
let migrate url =
  Migrations_sql.text |> String.split_on_char '\n'
  |> List.filter (fun line -> not (String.starts_with ~prefix:"--" (String.trim line)))
  |> String.concat "\n" |> String.split_on_char ';' |> List.map String.trim
  |> List.filter (fun statement -> statement <> "")
  |> List.iter (exec url)

let database =
  let name = Printf.sprintf "starter_test_%d" (Unix.getpid ()) in
  let url = Uri.with_path (Uri.of_string server) ("/" ^ name) |> Uri.to_string in
  exec server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name);
  exec server (Printf.sprintf "CREATE DATABASE %s" name);
  migrate url;
  match Orest_qb.Database.connect_uri url with
  | Error _ -> failwith "connect"
  | Ok database ->
      at_exit (fun () ->
          Lwt_main.run (Orest_qb.Database.close database);
          exec server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name));
      database

let handler =
  Server.handler ~logger:false ~title:"Notes API" Server_settings.default
    ~shutdown:(Server_shutdown.create ())
    (Starter_app.Notes.endpoints ~token:"test-token" database)

let send = Http_harness.send handler
let write = send ~token:"test-token"

let () =
  Http_assert.json (`List []) (send "/notes");
  (* Writing needs the token, and authentication runs before the body is read. *)
  Http_assert.status 401 (send ~method_:`POST ~json:{|{"title":"hi"}|} "/notes");
  let created =
    write ~method_:`POST ~json:{|{"title":"  First  ","body":"x"}|} "/notes"
  in
  Http_assert.status 201 created;
  Http_assert.json
    (`Assoc [ ("id", `Int 1); ("title", `String "First"); ("body", `String "x") ])
    created;
  (* A changeset's rule, checked before anything is sent. *)
  let blank = write ~method_:`POST ~json:{|{"title":" "}|} "/notes" in
  Http_assert.status 422 blank;
  Http_assert.validation ~field:"title" "can't be blank" blank;
  (* The database's unique constraint, answered as an error on the field. *)
  let duplicate = write ~method_:`POST ~json:{|{"title":"First"}|} "/notes" in
  Http_assert.status 422 duplicate;
  Http_assert.validation ~field:"title" "has already been taken" duplicate;
  let updated = write ~method_:`PUT ~json:{|{"title":"Renamed"}|} "/notes/1" in
  Http_assert.status 200 updated;
  Http_assert.json
    (`Assoc [ ("id", `Int 1); ("title", `String "Renamed"); ("body", `String "x") ])
    updated;
  Http_assert.status 404 (write ~method_:`PUT ~json:{|{"title":"Other"}|} "/notes/2");
  Http_assert.status 200 (send "/notes/1");
  Http_assert.status 404 (send "/notes/2");
  Http_assert.status 204 (write ~method_:`DELETE "/notes/1");
  Http_assert.status 404 (write ~method_:`DELETE "/notes/1");
  Http_assert.json (`List []) (send "/notes");
  (* The OpenAPI document is derived from the same declarations. *)
  Http_assert.status 200 (send "/openapi.json")
