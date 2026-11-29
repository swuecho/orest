(* What a server-rendered application (ADR 0005) needs from the framework, end to end
   through Server.handler: request facts and cookies, HTML and redirect responses with
   repeated Set-Cookie headers, handler-built responses in the contract, form and
   multipart bodies under the body limit, cookie authentication, and error answers
   that are not JSON. *)

open OUnit2

let settings : Server_settings.t =
  { Server_settings.default with max_json_body_bytes = 512 }

type reply = { status : int; headers : (string * string) list; body : string }

let send handler ?(headers = []) ?(method_ = `GET) ?(body = "") target =
  let response =
    Http.test handler
      (Http.request ~meth:method_ ~target ~client:"127.0.0.1:0" ~headers
         ~body:(Http.string_body body) ())
  in
  {
    status = Http.status_to_int response.status;
    headers = response.headers;
    body = Lwt_main.run (Http.read_response_body response);
  }

let header_values name reply =
  List.filter_map
    (fun (key, value) ->
      if String.equal (String.lowercase_ascii key) (String.lowercase_ascii name) then
        Some value
      else None)
    reply.headers

let header name reply = List.nth_opt (header_values name reply) 0
let int = string_of_int

let contains ~fragment text =
  let size = String.length fragment in
  let rec search index =
    index + size <= String.length text
    && (String.equal (String.sub text index size) fragment || search (index + 1))
  in
  search 0

let field name = function
  | `Assoc fields -> (
      match List.assoc_opt name fields with
      | Some value -> value
      | None -> assert_failure ("missing " ^ name))
  | _ -> assert_failure (name ^ ": not an object")

let html_types = [ "text/html"; "text/vnd.turbo-stream.html" ]
let page = Response.http ~media_types:html_types ()

(* The whole request as the handler's context: what a Rails-style controller reads
   its cookies, method, and path from. *)
let whole_request =
  Authentication.make ~security:Authentication.Security.public App_effect.return

(* ---- Request facts ---- *)

let test_cookies_are_parsed_raw _ =
  let request =
    Http.request
      ~headers:
        [
          ("Cookie", "session_token=eyJfcmFpbHMi--a1b2%3D;  theme = dark ;flag; =x");
          ("cookie", "session_token=older; quoted=\"v\"");
        ]
      ()
  in
  assert_equal
    [
      ("session_token", "eyJfcmFpbHMi--a1b2%3D");
      ("theme", "dark");
      ("session_token", "older");
      ("quoted", "\"v\"");
    ]
    (Http.cookies request);
  assert_equal (Some "eyJfcmFpbHMi--a1b2%3D") (Http.cookie request "session_token");
  assert_equal None (Http.cookie request "flag");
  assert_equal None (Http.cookie (Http.request ()) "session_token")

let test_request_builder_defaults _ =
  let request = Http.request () in
  assert_equal `GET (Http.meth request);
  assert_equal "/" (Http.target request);
  assert_equal "/" (Http.path request);
  assert_equal None (Http.client request);
  let request = Http.request ~meth:(`Other "PROPFIND") ~target:"/a/b%20c?x=1" () in
  assert_equal (`Other "PROPFIND") (Http.meth request);
  assert_equal "/a/b%20c" (Http.path request)

let facts_endpoint =
  Endpoint.implement ~auth:whole_request
    (Spec.post ~security:Authentication.Security.public ~operation_id:"facts"
       ~body:Api_codec.Request.no_body ~response:page
       Route.(root / "rooms" / "facts"))
    (fun request () ->
      let meth =
        match Http.meth request with
        | `GET -> "GET"
        | `POST -> "POST"
        | `PUT | `PATCH | `DELETE | `HEAD | `OPTIONS -> "other"
        | `Other name -> name
      in
      App_effect.return
        (Http.html ~status:`OK
           (String.concat "|"
              [
                meth;
                Http.target request;
                Http.path request;
                (match Http.client request with Some _ -> "client" | None -> "none");
                Option.value (Http.cookie request "session_token") ~default:"-";
              ])))

let handler ?policy endpoints =
  Server.handler ~logger:false ?policy ~title:"Campfire" settings
    ~shutdown:(Server_shutdown.create ()) endpoints

let test_server_fills_request_facts _ =
  let reply =
    send (handler [ facts_endpoint ]) ~method_:`POST
      ~headers:[ ("Cookie", "theme=dark; session_token=abc--def") ]
      "/rooms/facts?before=42&q=a%20b"
  in
  assert_equal ~printer:int 200 reply.status;
  assert_equal ~printer:Fun.id
    "POST|/rooms/facts?before=42&q=a%20b|/rooms/facts|client|abc--def" reply.body;
  assert_equal (Some "text/html; charset=utf-8") (header "Content-Type" reply)

(* ---- Response builders ---- *)

let test_response_builders _ =
  let html =
    Http.html
      ~headers:[ ("Content-Type", "text/plain"); ("X-A", "1") ]
      ~status:`OK "<p>"
  in
  assert_equal
    [ ("X-A", "1"); ("Content-Type", "text/html; charset=utf-8") ]
    html.headers;
  let redirect = Http.redirect ~headers:[ ("location", "/old") ] "/rooms/1" in
  assert_equal (Http.status_to_int `Found) (Http.status_to_int redirect.status);
  assert_equal [ ("Location", "/rooms/1") ] redirect.headers;
  assert_equal "" redirect.body;
  let see_other = Http.redirect ~status:`See_Other "/" in
  assert_equal 303 (Http.status_to_int see_other.status);
  let image = Http.bytes ~status:`OK ~content_type:"image/png" "\137PNG\000" in
  assert_equal [ ("Content-Type", "image/png") ] image.headers;
  assert_equal "\137PNG\000" image.body

let sign_in =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post_no_body ~security:Authentication.Security.public
       ~operation_id:"createSession" ~response:page
       Route.(root / "session"))
    (fun () ->
      App_effect.return
        (Http.redirect ~status:`See_Other
           ~headers:
             [
               Http.set_cookie ~path:"/" ~http_only:true "session_token" "abc--def";
               Http.set_cookie ~path:"/" ~max_age:600 ~same_site:`Lax "remember" "1";
             ]
           "/rooms"))

let test_set_cookie_headers_stay_separate _ =
  let reply = send (handler [ sign_in ]) ~method_:`POST "/session" in
  assert_equal ~printer:int 303 reply.status;
  assert_equal (Some "/rooms") (header "Location" reply);
  assert_equal
    [
      "session_token=abc--def; Path=/; HttpOnly";
      "remember=1; Path=/; Max-Age=600; SameSite=Lax";
    ]
    (header_values "Set-Cookie" reply)

(* ---- Handler-built responses in the contract and the client ---- *)

let show_room () =
  Spec.get ~security:Authentication.Security.public ~operation_id:"showRoom"
    ~response:page
    Route.(root / "rooms" /: Route.param ~name:"id" Scalar_codec.int)

let show_room_endpoint =
  Endpoint.implement ~auth:Authentication.public (show_room ()) (fun id () ->
      App_effect.return
        (if id = 0 then Http.redirect "/rooms/1"
         else Http.html ~status:`OK (Printf.sprintf "<h1>Room %d</h1>" id)))

let test_http_response_is_documented_as_default _ =
  let contract = Endpoint.contract show_room_endpoint in
  (match contract.responses with
  | { status = "default"; schema = Some schema; media_types; description; _ } :: _ ->
      assert_equal (`Assoc [ ("type", `String "string") ]) schema;
      assert_equal html_types media_types;
      assert_equal "Response rendered by the handler" description
  | _ -> assert_failure "the success is documented as the default response");
  let document = Openapi_document.json [ contract ] in
  Openapi_assert.validate document;
  let default =
    document |> field "paths" |> field "/rooms/{id}" |> field "get" |> field "responses"
    |> field "default"
  in
  assert_equal
    (`Assoc
       (List.map
          (fun media ->
            (media, `Assoc [ ("schema", `Assoc [ ("type", `String "string") ]) ]))
          html_types))
    (field "content" default);
  assert_raises (Invalid_argument "Response.http: media_types must not be empty")
    (fun () -> Response.http ~media_types:[] ())

let test_http_response_is_sent_unchanged _ =
  let handler = handler [ show_room_endpoint ] in
  let room = send handler "/rooms/7" in
  assert_equal ~printer:int 200 room.status;
  assert_equal "<h1>Room 7</h1>" room.body;
  let moved = send handler "/rooms/0" in
  assert_equal ~printer:int 302 moved.status;
  assert_equal (Some "/rooms/1") (header "Location" moved);
  let client =
    Client.make
      ~transport:(Http_harness.transport handler)
      ~base_url:"http://localhost" ()
  in
  match Lwt_main.run (Client.call client (show_room ()) 7) with
  | Ok body -> assert_equal "<h1>Room 7</h1>" body
  | Error error -> assert_failure (Format.asprintf "%a" Client.pp_error error)

let test_mock_and_conformance_accept_html _ =
  let operations = [ Endpoint.contract show_room_endpoint ] in
  let mock = send (Contract_mock.handler operations) "/rooms/3" in
  assert_equal ~printer:int 200 mock.status;
  assert_equal (Some "text/html") (header "Content-Type" mock);
  assert_equal []
    (Conformance.check_response operations ~method_:`GET ~target:"/rooms/3" ~status:200
       ~body:"<h1>not JSON</h1>")

(* ---- Form bodies ---- *)

type message = { body : string; attachment : Form_data.file option }

let message_form =
  Api_codec.Request.form
    ~schema:
      (`Assoc
         [
           ("type", `String "object");
           ( "properties",
             `Assoc
               [
                 ("message[body]", `Assoc [ ("type", `String "string") ]);
                 ( "message[attachment]",
                   `Assoc
                     [
                       ("type", `String "string");
                       ("contentMediaType", `String "application/octet-stream");
                     ] );
               ] );
         ])
    ~decode:(fun (form : Form_data.t) ->
      match List.assoc_opt "message[body]" form.fields with
      | None -> Error "message[body] is required"
      | Some body ->
          Ok
            {
              body;
              attachment =
                List.find_opt
                  (fun (file : Form_data.file) ->
                    String.equal file.name "message[attachment]" && file.filename <> "")
                  form.files;
            })
    ~encode:(fun message ->
      {
        Form_data.fields = [ ("message[body]", message.body) ];
        files = Option.to_list message.attachment;
      })
    ~validate:(fun message ->
      if String.trim message.body = "" && Option.is_none message.attachment then
        Validation.invalid "message[body]" "can't be blank"
      else Validation.valid message)

let describe message =
  match message.attachment with
  | None -> Printf.sprintf "text:%s" message.body
  | Some file ->
      Printf.sprintf "text:%s file:%s %s %d" message.body file.filename
        file.content_type (String.length file.data)

let create_message ?policy () =
  Spec.post ?policy ~security:Authentication.Security.public
    ~operation_id:"createMessage" ~body:message_form ~response:page
    Route.(root / "rooms" / "messages")

let create_upload () =
  Spec.post
    ~max_body_bytes:(4 * 1024 * 1024)
    ~security:Authentication.Security.public ~operation_id:"createUpload"
    ~body:message_form ~response:page
    Route.(root / "rooms" / "uploads")

let form_endpoints =
  let reply message =
    App_effect.return (Http.html ~status:`Created (describe message))
  in
  [
    Endpoint.implement ~auth:Authentication.public (create_message ()) (fun () -> reply);
    Endpoint.implement ~auth:Authentication.public (create_upload ()) (fun () -> reply);
  ]

let boundary = "----WebKitFormBoundaryq8rjYYrB4yXbCgM3"

let multipart_body ?(data = "\137PNG\r\n--\000\255") () =
  String.concat "\r\n"
    [
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="message[body]"|};
      "";
      "see attached";
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="message[attachment]"; filename="pixel.png"|};
      "Content-Type: image/png";
      "";
      data;
      "--" ^ boundary ^ "--";
      "";
    ]

let multipart_type = Printf.sprintf {|multipart/form-data; boundary="%s"|} boundary

let test_form_contract _ =
  let contract = Spec.contract (create_message ()) in
  (match contract.request_body with
  | Some body ->
      assert_equal
        [ "application/x-www-form-urlencoded"; "multipart/form-data" ]
        body.media_types
  | None -> assert_failure "a form body is documented");
  let document = Openapi_document.json [ contract ] in
  Openapi_assert.validate document;
  let content =
    document |> field "paths" |> field "/rooms/messages" |> field "post"
    |> field "requestBody" |> field "content"
  in
  ignore (field "application/x-www-form-urlencoded" content |> field "schema");
  ignore (field "multipart/form-data" content |> field "schema");
  assert_equal []
    (Conformance.check_request [ contract ] ~method_:`POST ~target:"/rooms/messages"
       ~json:(Some "message%5Bbody%5D=hi"))

let test_form_bodies_through_the_server _ =
  let handler = handler form_endpoints in
  let post ?(headers = []) content_type body =
    send handler ~method_:`POST
      ~headers:(("Content-Type", content_type) :: headers)
      ~body "/rooms/messages"
  in
  let urlencoded =
    post "application/x-www-form-urlencoded" "message%5Bbody%5D=Hello+room"
  in
  assert_equal ~printer:int 201 urlencoded.status;
  assert_equal ~printer:Fun.id "text:Hello room" urlencoded.body;
  let multipart = post multipart_type (multipart_body ~data:"\137PNG" ()) in
  assert_equal ~printer:int 201 multipart.status;
  assert_equal ~printer:Fun.id "text:see attached file:pixel.png image/png 4"
    multipart.body;
  let json = post "application/json" {|{"message":{"body":"hi"}}|} in
  assert_equal ~printer:int 415 json.status;
  let malformed = post multipart_type "--nope" in
  assert_equal ~printer:int 400 malformed.status;
  let missing = post "multipart/form-data" (multipart_body ()) in
  assert_equal ~printer:int 400 missing.status;
  let blank = post "application/x-www-form-urlencoded" "message%5Bbody%5D=+" in
  assert_equal ~printer:int 422 blank.status;
  let undecodable = post "application/x-www-form-urlencoded" "other=1" in
  assert_equal ~printer:int 400 undecodable.status;
  (* The server's 512-byte JSON limit applies to a form endpoint without its own. *)
  let too_large =
    post "application/x-www-form-urlencoded" ("message%5Bbody%5D=" ^ String.make 600 'a')
  in
  assert_equal ~printer:int 413 too_large.status

(* An upload endpoint raises the limit far above the server's 512-byte JSON limit, and
   its own limit still applies, declared or streamed. *)
let test_multi_megabyte_upload _ =
  let handler = handler form_endpoints in
  let upload ?(headers = []) data =
    send handler ~method_:`POST
      ~headers:(("Content-Type", multipart_type) :: headers)
      ~body:(multipart_body ~data ()) "/rooms/uploads"
  in
  let three_megabytes =
    String.init (3 * 1024 * 1024) (fun index -> Char.chr (index mod 256))
  in
  let accepted = upload three_megabytes in
  assert_equal ~printer:int 201 accepted.status;
  assert_equal ~printer:Fun.id
    (Printf.sprintf "text:see attached file:pixel.png image/png %d" (3 * 1024 * 1024))
    accepted.body;
  let five_megabytes = String.make (5 * 1024 * 1024) 'x' in
  assert_equal ~printer:int 413 (upload five_megabytes).status;
  let declared =
    upload ~headers:[ ("Content-Length", string_of_int (5 * 1024 * 1024)) ] "small"
  in
  assert_equal ~printer:int 413 declared.status

let test_client_encodes_forms _ =
  let handler = handler form_endpoints in
  let seen = ref [] in
  let client =
    Client.make
      ~transport:(fun request ->
        seen := request.headers;
        Http_harness.transport handler request)
      ~base_url:"http://localhost" ()
  in
  let call message =
    match Lwt_main.run (Client.call client (create_message ()) message) with
    | Ok body -> body
    | Error error -> assert_failure (Format.asprintf "%a" Client.pp_error error)
  in
  assert_equal ~printer:Fun.id "text:a & b" (call { body = "a & b"; attachment = None });
  assert_equal (Some "application/x-www-form-urlencoded")
    (List.assoc_opt "Content-Type" !seen);
  let file =
    {
      Form_data.name = "message[attachment]";
      filename = "notes.txt";
      content_type = "text/plain";
      data = "line one\r\n--line two";
    }
  in
  assert_equal ~printer:Fun.id "text:x file:notes.txt text/plain 20"
    (call { body = "x"; attachment = Some file });
  match List.assoc_opt "Content-Type" !seen with
  | Some content_type
    when String.starts_with ~prefix:"multipart/form-data;" content_type ->
      ()
  | _ -> assert_failure "a body with a file is sent as multipart"

(* ---- Cookie authentication ---- *)

let session = Authentication.Security.cookie ~cookie:"session_token" ()

let session_scheme =
  Authentication.cookie ~cookie:"session_token" (function
    | "abc--def" -> App_effect.return "ada"
    | _ -> App_effect.fail App_error.Unauthorized)

let signed_in =
  Authentication.map_effect
    (fun auth -> App_effect.return (Authentication.principal auth))
    session_scheme.required

let list_rooms ?policy () =
  Spec.get ?policy ~security:session.required ~operation_id:"listRooms" ~response:page
    Route.(root / "rooms")

let rooms_endpoint ?policy () =
  Endpoint.implement ~auth:signed_in (list_rooms ?policy ()) (fun user ->
      App_effect.return (Http.html ~status:`OK ("rooms of " ^ user)))

let test_cookie_authentication _ =
  let handler = handler [ rooms_endpoint () ] in
  assert_equal ~printer:int 401 (send handler "/rooms").status;
  assert_equal ~printer:int 401
    (send handler ~headers:[ ("Cookie", "session_token=forged") ] "/rooms").status;
  let reply = send handler ~headers:[ ("Cookie", "session_token=abc--def") ] "/rooms" in
  assert_equal ~printer:int 200 reply.status;
  assert_equal "rooms of ada" reply.body;
  let seen = ref [] in
  let client =
    Client.make
      ~token:(fun () -> Some "abc--def")
      ~transport:(fun request ->
        seen := request.headers;
        Http_harness.transport handler request)
      ~base_url:"http://localhost" ()
  in
  (match Lwt_main.run (Client.call client (list_rooms ())) with
  | Ok body -> assert_equal "rooms of ada" body
  | Error error -> assert_failure (Format.asprintf "%a" Client.pp_error error));
  assert_equal (Some "session_token=abc--def") (List.assoc_opt "Cookie" !seen);
  assert_bool "a cookie scheme sends no Authorization header"
    (not (List.mem_assoc "Authorization" !seen))

let test_cookie_scheme_is_documented _ =
  let document = Openapi_document.json [ Endpoint.contract (rooms_endpoint ()) ] in
  Openapi_assert.validate document;
  assert_equal
    (`Assoc
       [
         ("type", `String "apiKey");
         ("in", `String "cookie");
         ("name", `String "session_token");
         ("description", `String "The session_token cookie");
       ])
    (document |> field "components" |> field "securitySchemes"
   |> field "session_tokenAuth");
  assert_raises
    (Invalid_argument "Authentication.scheme: a cookie is documented by Security.cookie")
    (fun () ->
      Authentication.scheme ~kind:(Api_contract.Cookie_token "session") ~scheme:"Token"
        (fun _ -> App_effect.return ()))

(* ---- Error answers that are not JSON ---- *)

let failures = ref []

let capture_logs run =
  let previous = Logs.reporter () in
  failures := [];
  Logs.set_reporter
    {
      Logs.report =
        (fun _source _level ~over k message ->
          message (fun ?header:_ ?tags:_ format ->
              Format.kasprintf
                (fun line ->
                  failures := line :: !failures;
                  over ();
                  k ())
                format));
    };
  Fun.protect ~finally:(fun () -> Logs.set_reporter previous) run

let html_policy =
  Error_policy.make
    ~respond:(fun request error ->
      let wants_json =
        match Http.header request "Accept" with
        | Some accept -> String.equal accept "application/json"
        | None -> false
      in
      match error with
      | _ when wants_json -> None
      | App_error.Missing_token -> Some (Http.redirect "/session/new")
      | App_error.Not_found _ ->
          Some (Http.html ~status:`Not_Found "<h1>Not found</h1>")
      | App_error.Method_not_allowed _ ->
          Some (Http.html ~status:`Method_Not_Allowed "<h1>Not allowed</h1>")
      | App_error.Infrastructure_failure _ ->
          Some (Http.html ~status:`Internal_Server_Error "<h1>Sorry</h1>")
      | _ -> None)
    ~respond_request_error:(fun request error ->
      match (error, Http.path request) with
      | Request_error.Unsupported_media_type, "/rooms/messages" ->
          Some (Http.html ~status:`Unsupported_Media_Type "<h1>Use the form</h1>")
      | _ -> None)
    ()

exception Template_missing
exception Middleware_down

let broken_endpoint =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~policy:html_policy ~security:Authentication.Security.public
       ~operation_id:"broken" ~response:page
       Route.(root / "broken"))
    (fun () -> raise Template_missing)

let test_error_hooks_answer_endpoint_errors _ =
  let handler =
    handler ~policy:html_policy
      [
        rooms_endpoint ~policy:html_policy ();
        broken_endpoint;
        Endpoint.implement ~auth:Authentication.public
          (create_message ~policy:html_policy ()) (fun () message ->
            App_effect.return (Http.html ~status:`OK (describe message)));
      ]
  in
  let redirected = send handler "/rooms" in
  assert_equal ~printer:int 302 redirected.status;
  assert_equal (Some "/session/new") (header "Location" redirected);
  let json = send handler ~headers:[ ("Accept", "application/json") ] "/rooms" in
  assert_equal ~printer:int 401 json.status;
  assert_equal (Some "application/json") (header "Content-Type" json);
  let unsupported =
    send handler ~method_:`POST
      ~headers:[ ("Content-Type", "application/json") ]
      ~body:"{}" "/rooms/messages"
  in
  assert_equal ~printer:int 415 unsupported.status;
  assert_equal "<h1>Use the form</h1>" unsupported.body;
  capture_logs (fun () ->
      let broken = send handler "/broken" in
      assert_equal ~printer:int 500 broken.status;
      assert_equal "<h1>Sorry</h1>" broken.body);
  assert_bool "the infrastructure failure is still logged"
    (List.exists (contains ~fragment:"Template_missing") !failures)

let test_error_hooks_answer_router_fallbacks _ =
  let handler = handler ~policy:html_policy [ rooms_endpoint ~policy:html_policy () ] in
  let missing = send handler "/nowhere" in
  assert_equal ~printer:int 404 missing.status;
  assert_equal "<h1>Not found</h1>" missing.body;
  assert_equal (Some "text/html; charset=utf-8") (header "Content-Type" missing);
  let wrong = send handler ~method_:`DELETE "/rooms" in
  assert_equal ~printer:int 405 wrong.status;
  assert_equal "<h1>Not allowed</h1>" wrong.body;
  assert_equal (Some "GET, HEAD") (header "Allow" wrong);
  let raising =
    Server.handler ~logger:false ~policy:html_policy
      ~middleware:[ (fun _next _request -> raise Middleware_down) ]
      ~title:"Campfire" settings ~shutdown:(Server_shutdown.create ()) []
  in
  capture_logs (fun () ->
      let failed = send raising "/rooms" in
      assert_equal ~printer:int 500 failed.status;
      assert_equal "<h1>Sorry</h1>" failed.body);
  assert_bool "an escaped exception is still logged"
    (List.exists (contains ~fragment:"Middleware_down") !failures)

let () =
  run_test_tt_main
    ("server-rendered applications"
    >::: [
           "cookies are parsed raw" >:: test_cookies_are_parsed_raw;
           "request builder defaults" >:: test_request_builder_defaults;
           "server fills request facts" >:: test_server_fills_request_facts;
           "response builders" >:: test_response_builders;
           "Set-Cookie headers stay separate" >:: test_set_cookie_headers_stay_separate;
           "http response is documented as default"
           >:: test_http_response_is_documented_as_default;
           "http response is sent unchanged" >:: test_http_response_is_sent_unchanged;
           "mock and conformance accept HTML" >:: test_mock_and_conformance_accept_html;
           "form contract" >:: test_form_contract;
           "form bodies through the server" >:: test_form_bodies_through_the_server;
           "multi-megabyte upload" >:: test_multi_megabyte_upload;
           "client encodes forms" >:: test_client_encodes_forms;
           "cookie authentication" >:: test_cookie_authentication;
           "cookie scheme is documented" >:: test_cookie_scheme_is_documented;
           "error hooks answer endpoint errors"
           >:: test_error_hooks_answer_endpoint_errors;
           "error hooks answer router fallbacks"
           >:: test_error_hooks_answer_router_fallbacks;
         ])
