(* The test drives the same handler [Server.run] serves, in process and without a
   socket, so middleware, error rendering, and the endpoints are all exercised. *)

open Orest_web_runtime
open Orest_web_testing

let handler =
  Server.handler ~logger:false ~title:"Notes API" Server_settings.default
    ~shutdown:(Server_shutdown.create ())
    (Starter.Notes.endpoints ~token:"test-token" (Starter.Notes.create_store ()))

let send = Http_harness.send handler

let () =
  Http_assert.json (`List []) (send "/notes");
  (* Writing needs the token, and authentication runs before the body is read. *)
  Http_assert.status 401 (send ~method_:`POST ~json:{|{"text":"hi"}|} "/notes");
  let created =
    send ~method_:`POST ~token:"test-token" ~json:{|{"text":"  first note  "}|} "/notes"
  in
  Http_assert.status 201 created;
  Http_assert.json (`Assoc [ ("id", `Int 1); ("text", `String "first note") ]) created;
  let blank = send ~method_:`POST ~token:"test-token" ~json:{|{"text":" "}|} "/notes" in
  Http_assert.status 422 blank;
  Http_assert.validation ~field:"text" "must not be empty" blank;
  Http_assert.status 200 (send "/notes/1");
  Http_assert.status 404 (send "/notes/2");
  Http_assert.status 204 (send ~method_:`DELETE ~token:"test-token" "/notes/1");
  Http_assert.json (`List []) (send "/notes");
  (* The OpenAPI document is derived from the same declarations. *)
  Http_assert.status 200 (send "/openapi.json")
