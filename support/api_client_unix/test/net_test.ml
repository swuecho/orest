(* End-to-end tests for the network transport. An httpun server is started on an
   ephemeral loopback port and the real {!Api_client} runtime drives real TCP requests
   through it, so request framing, the response body, and each error path are exercised
   over a socket rather than through a stub. *)

open OUnit2

let run = Lwt_main.run

let member key = function
  | `Assoc fields -> List.assoc key fields
  | _ -> assert_failure (key ^ " is not an object")

let contains haystack needle =
  let haystack_length = String.length haystack in
  let needle_length = String.length needle in
  let rec loop index =
    if index + needle_length > haystack_length then false
    else if String.equal (String.sub haystack index needle_length) needle then true
    else loop (index + 1)
  in
  loop 0

let json_schema = `Assoc [ ("type", `String "object") ]
let string_schema = `Assoc [ ("type", `String "string") ]

let parameter name location =
  {
    Api_contract.name;
    location;
    required = false;
    description = None;
    schema = string_schema;
  }

let response status =
  {
    Api_contract.status;
    description = "response";
    schema = Some json_schema;
    headers = [];
  }

let operation ?(parameters = []) ?request_body ?(security = Api_contract.No_security)
    ~meth ~path ~operation_id status =
  {
    Api_contract.meth;
    path;
    tags = [];
    summary = "";
    description = None;
    operation_id;
    deprecated = false;
    parameters;
    request_body;
    responses = [ response status ];
    security;
  }

let echo_operation =
  operation ~meth:`GET ~path:"/echo" ~operation_id:"echo"
    ~parameters:[ parameter "greeting" `Query ]
    "200"

let create_operation =
  operation ~meth:`POST ~path:"/echo" ~operation_id:"create"
    ~request_body:{ Api_contract.schema = json_schema; required = true }
    "201"

let missing_operation =
  operation ~meth:`GET ~path:"/missing" ~operation_id:"missing" "200"

let slow_operation = operation ~meth:`GET ~path:"/slow" ~operation_id:"slow" "200"

let token_scheme : Api_contract.security_scheme =
  {
    scheme_name = "TokenAuth";
    scheme_kind = Header_token;
    header_scheme = "Token";
    description = "test";
  }

let secret_operation =
  operation ~meth:`GET ~path:"/echo" ~operation_id:"secret" "200"
    ~security:(Api_contract.Required_token token_scheme)

let operations =
  [
    echo_operation;
    create_operation;
    missing_operation;
    slow_operation;
    secret_operation;
  ]

(* The server echoes what it received so the test can assert on the request that crossed
   the socket, not only on the response. A [1s] delay on [/slow] lets the client's own
   timeout win the race. *)
let respond (request : Httpun.Request.t) body =
  let open Lwt.Syntax in
  if String.equal request.target "/slow" then
    let+ () = Lwt_unix.sleep 1.0 in
    (`OK, `Assoc [])
  else if String.equal request.target "/missing" then Lwt.return (`Not_found, `Assoc [])
  else
    let content =
      `Assoc
        [
          ("method", `String (Httpun.Method.to_string request.meth));
          ("target", `String request.target);
          ( "authorization",
            `String
              (Option.value
                 (Httpun.Headers.get request.headers "authorization")
                 ~default:"") );
          ("body", `String body);
        ]
    in
    let status =
      if String.equal (Httpun.Method.to_string request.meth) "POST" then `Created
      else `OK
    in
    Lwt.return (status, content)

let request_handler respond reqd =
  let request = Httpun.Reqd.request reqd in
  let body = Httpun.Reqd.request_body reqd in
  let buffer = Buffer.create 64 in
  let rec on_read bigstring ~off ~len =
    Buffer.add_string buffer (Bigstringaf.substring bigstring ~off ~len);
    Httpun.Body.Reader.schedule_read body ~on_eof ~on_read
  and on_eof () =
    Lwt.async (fun () ->
        Lwt.catch
          (fun () ->
            let open Lwt.Syntax in
            let* status, json = respond request (Buffer.contents buffer) in
            let body = Yojson.Safe.to_string json in
            let response =
              Httpun.Response.create
                ~headers:
                  (Httpun.Headers.of_list
                     [
                       ("content-type", "application/json");
                       ("content-length", string_of_int (String.length body));
                       ("connection", "close");
                     ])
                status
            in
            Httpun.Reqd.respond_with_string reqd response body;
            Lwt.return_unit)
          (fun _ -> Lwt.return_unit))
  in
  Httpun.Body.Reader.schedule_read body ~on_eof ~on_read

let start_server respond =
  let open Lwt.Syntax in
  let listen = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Lwt_unix.setsockopt listen Unix.SO_REUSEADDR true;
  let* () = Lwt_unix.bind listen (Unix.ADDR_INET (Unix.inet_addr_loopback, 0)) in
  Lwt_unix.listen listen 8;
  let port =
    match Lwt_unix.getsockname listen with
    | Unix.ADDR_INET (_, port) -> port
    | _ -> assert false
  in
  let connection_handler =
    Httpun_lwt_unix.Server.create_connection_handler
      ~request_handler:(fun _addr gluten_reqd ->
        request_handler respond gluten_reqd.Gluten.reqd)
      ~error_handler:(fun _addr ?request:_ _error _respond -> ())
  in
  let stopped = ref false in
  let rec accept () =
    if !stopped then Lwt.return_unit
    else
      Lwt.catch
        (fun () ->
          let* client, addr = Lwt_unix.accept listen in
          if !stopped then Lwt_unix.close client
          else (
            Lwt.async (fun () ->
                Lwt.catch
                  (fun () -> connection_handler addr client)
                  (fun _ -> Lwt.return_unit));
            accept ()))
        (fun _ -> Lwt.return_unit)
  in
  Lwt.async accept;
  let stop () =
    stopped := true;
    Lwt.catch (fun () -> Lwt_unix.close listen) (fun _ -> Lwt.return_unit)
  in
  Lwt.return (port, stop)

let with_server respond test =
  run
    (let open Lwt.Syntax in
     let* port, stop = start_server respond in
     let base_url = Printf.sprintf "http://127.0.0.1:%d" port in
     Lwt.finalize (fun () -> test base_url) stop)

let client ?(auth = fun () -> None) ?timeout base_url =
  Api_client.make ~auth
    ~transport:(Api_client_unix.transport ?timeout ())
    ~base_url ~operations ()

let expect_ok = function
  | Ok json -> json
  | Error error ->
      assert_failure (Format.asprintf "unexpected error: %a" Api_client.pp_error error)

let test_get _ =
  with_server respond (fun base_url ->
      let open Lwt.Syntax in
      let* result =
        Api_client.call_json ~operation_id:"echo"
          ~query:[ ("greeting", "hi there") ]
          (client base_url)
      in
      let json = expect_ok result in
      assert_equal (`String "GET") (member "method" json);
      assert_equal (`String "/echo?greeting=hi%20there") (member "target" json);
      Lwt.return_unit)

let test_auth_header _ =
  with_server respond (fun base_url ->
      let open Lwt.Syntax in
      let* result =
        Api_client.call_json ~operation_id:"secret"
          (client ~auth:(fun () -> Some "secret") base_url)
      in
      let json = expect_ok result in
      assert_equal (`String "Token secret") (member "authorization" json);
      Lwt.return_unit)

let test_post_body _ =
  with_server respond (fun base_url ->
      let open Lwt.Syntax in
      let* result =
        Api_client.call_json ~operation_id:"create"
          ~body:(`Assoc [ ("name", `String "x") ])
          (client base_url)
      in
      let json = expect_ok result in
      assert_equal (`String "POST") (member "method" json);
      assert_equal (`String {|{"name":"x"}|}) (member "body" json);
      Lwt.return_unit)

let test_unexpected_status _ =
  with_server respond (fun base_url ->
      let open Lwt.Syntax in
      let* result = Api_client.call ~operation_id:"missing" (client base_url) in
      (match result with
      | Error (Api_client.Unexpected_status { status = 404; _ }) -> ()
      | Error error ->
          assert_failure
            ("expected a 404, got " ^ Format.asprintf "%a" Api_client.pp_error error)
      | Ok _ -> assert_failure "expected a 404");
      Lwt.return_unit)

let test_timeout _ =
  with_server respond (fun base_url ->
      let open Lwt.Syntax in
      let* result =
        Api_client.call ~operation_id:"slow" (client ~timeout:0.1 base_url)
      in
      (match result with
      | Error (Api_client.Transport { diagnostic; _ }) ->
          assert_bool
            ("timeout diagnostic mentions timing out: " ^ diagnostic)
            (contains diagnostic "timed out")
      | Error error ->
          assert_failure
            ("expected a transport timeout, got "
            ^ Format.asprintf "%a" Api_client.pp_error error)
      | Ok _ -> assert_failure "expected a transport timeout");
      Lwt.return_unit)

let test_https_rejected _ =
  let transport = Api_client_unix.transport () in
  let request =
    {
      Api_client.method_ = "GET";
      url = "https://example.com/";
      headers = [];
      body = None;
    }
  in
  match run (transport request) with
  | Error message ->
      assert_bool
        ("https diagnostic: " ^ message)
        (contains message "supports http:// only")
  | Ok _ -> assert_failure "https must be rejected without a TLS configuration"

let test_connection_refused _ =
  (* Bind an ephemeral port and close it so the connect is refused deterministically
     rather than depending on a fixed port being unused. *)
  let socket = Lwt_unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  run (Lwt_unix.bind socket (Unix.ADDR_INET (Unix.inet_addr_loopback, 0)));
  let port =
    match Lwt_unix.getsockname socket with
    | Unix.ADDR_INET (_, port) -> port
    | _ -> assert false
  in
  run (Lwt_unix.close socket);
  let base_url = Printf.sprintf "http://127.0.0.1:%d" port in
  match run (Api_client.call ~operation_id:"echo" (client base_url)) with
  | Error (Api_client.Transport _) -> ()
  | Error error ->
      assert_failure
        ("expected a transport failure, got "
        ^ Format.asprintf "%a" Api_client.pp_error error)
  | Ok _ -> assert_failure "expected a transport failure"

let suite =
  "network transport"
  >::: [
         "get with query" >:: test_get;
         "auth header" >:: test_auth_header;
         "post body" >:: test_post_body;
         "unexpected status" >:: test_unexpected_status;
         "timeout" >:: test_timeout;
         "https rejected" >:: test_https_rejected;
         "connection refused" >:: test_connection_refused;
       ]

let () = run_test_tt_main suite
