(* Serve the API contract as a mock, so a frontend or another consumer can develop
   against the documented shapes without a database. Every documented
   operation answers an example of its first success response; unmatched paths answer a
   JSON 404. The mock is built from the same specs as the OpenAPI export, so it needs no
   DATABASE_URL and never opens a connection. *)

let () =
  let port = ref 8080 in
  let interface = ref "127.0.0.1" in
  let options =
    [
      ("--port", Arg.Set_int port, "Port to listen on (default: 8080)");
      ("--interface", Arg.Set_string interface, "Interface to bind (default: 127.0.0.1)");
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "mock_server [--interface HOST] [--port PORT]";
  let mock = Contract_mock.handler (App.contracts ()) in
  let settings =
    { Server_settings.default with interface = !interface; port = !port }
  in
  Lwt_main.run
    (Server.run ~title:App.api_title ~docs:false
       ~routes:[ Dream.any "/**" mock ]
       settings [])
