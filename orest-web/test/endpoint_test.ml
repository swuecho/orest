open OUnit2

let json_body ~schema ~encode decode =
  Api_codec.Request.make ~validate:Validation.valid ~schema ~decode ~encode

(* A test client reads the raw JSON, so the wire type is the JSON itself. *)
let json_response ?status ?headers ~description ~schema encode =
  Response.json ?status ?headers ~description
    (Api_codec.Response.contramap encode
       (Api_codec.Response.make ~encode:Fun.id ~decode:Result.ok ~schema))

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

(* A principal type local to the framework tests; nothing here depends on an
   application's users. *)
type principal = { id : int }

let token = Authentication.scheme ~scheme:"Token"

let limit_codec =
  Scalar_codec.(
    refine
      (fun value ->
        if Int32.compare value 1l < 0 || Int32.compare value 100l > 0 then
          Error "must be between 1 and 100"
        else Ok value)
      Fun.id int32)

let offset_codec =
  Scalar_codec.(
    refine
      (fun value ->
        if Int32.compare value 0l < 0 then Error "must be greater than or equal to 0"
        else Ok value)
      Fun.id int32)

let name_of_yojson = function
  | `Assoc fields -> (
      match List.assoc_opt "name" fields with
      | Some (`String name) -> Ok name
      | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let name_to_yojson name = `Assoc [ ("name", `String name) ]

let validate_name name =
  let name = String.trim name in
  if name = "" then Validation.invalid "name" "can't be blank"
  else Validation.valid name

type test_error = Request of Request_error.t | Application of App_error.t

let run body =
  let open Lwt_result.Syntax in
  let operation =
    let* decoded =
      Http.request
        ~headers:[ ("Content-Type", "application/json") ]
        ~body:(Http.string_body body) ()
      |> Request_body.decode_body name_of_yojson
      |> Lwt.map (Result.map_error (fun error -> Request error))
    in
    validate_name decoded
    |> Result.map_error (fun errors -> Application (App_error.invalid_input errors))
    |> Lwt.return
  in
  Lwt_main.run operation

let test_malformed_json _ =
  match run "{" with
  | Error (Request (Request_error.Malformed_body _)) -> ()
  | _ -> assert_failure "expected malformed JSON to produce Malformed_body"

let test_invalid_input _ =
  match run {|{"name":"   "}|} with
  | Error (Application (App_error.Invalid_input errors)) ->
      assert_equal [ { Validation.field = "name"; message = "can't be blank" } ] errors
  | _ -> assert_failure "expected a blank name to produce Invalid_input"

let test_valid_input _ = assert_equal (Ok "Alice") (run {|{"name":" Alice "}|})

let test_unsupported_media_type _ =
  let request =
    Http.request
      ~headers:[ ("Content-Type", "text/plain") ]
      ~body:(Http.string_body "{}") ()
  in
  match Request_body.decode_body name_of_yojson request |> Lwt_main.run with
  | Error Request_error.Unsupported_media_type -> ()
  | _ -> assert_failure "expected Unsupported_media_type"

let test_payload_too_large _ =
  let request =
    Http.request
      ~headers:[ ("Content-Type", "application/json") ]
      ~body:(Http.string_body {|{"name":"x"}|})
      ()
  in
  match
    Request_body.decode_body ~max_bytes:4 name_of_yojson request |> Lwt_main.run
  with
  | Error Request_error.Payload_too_large -> ()
  | _ -> assert_failure "expected Payload_too_large"

(* The request's own limit applies when the endpoint sets none, and its absence falls
   back to the default. *)
let test_configured_body_limit _ =
  let decode ?body_limit () =
    Http.request ?body_limit
      ~headers:[ ("Content-Type", "application/json") ]
      ~body:(Http.string_body {|{"name":"x"}|})
      ()
    |> Request_body.decode_body name_of_yojson
    |> Lwt_main.run
  in
  assert_equal (Ok "x") (decode ());
  assert_equal (Error Request_error.Payload_too_large) (decode ~body_limit:4 ());
  assert_equal (Ok "x") (decode ~body_limit:64 ())

(* The Dream adapter carries the server's configured limit to the endpoint. *)
let test_dream_body_limit _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~operation_id:"limited"
         ~body:
           (Api_codec.Request.make ~decode:name_of_yojson ~encode:name_to_yojson
              ~validate:Validation.valid ~schema:(`Assoc []))
         ~response:(Response.no_content ()) ~security:Authentication.Security.public
         Route.(root / "limited"))
      (fun () _name -> App_effect.return ())
  in
  let status handler =
    Dream.request ~method_:`POST
      ~headers:[ ("Content-Type", "application/json") ]
      {|{"name":"x"}|}
    |> handler |> Lwt_main.run |> Dream.status |> Dream.status_to_int
  in
  let handler = Dream_adapter.handler endpoint in
  assert_equal 204 (status handler);
  assert_equal 413 (status (Dream_adapter.limit_json_body ~max_bytes:4 handler));
  assert_equal 204 (status (Dream_adapter.limit_json_body ~max_bytes:64 handler))

let test_missing_token _ =
  let request = Dream.request "" in
  let authenticate _ = assert_failure "authentication should not run" in
  assert_equal (Error App_error.Missing_token)
    (Authentication.resolve (token authenticate).required (Http.request ())
    |> Lwt_main.run);
  let response =
    Dream_adapter.respond_error (Error_policy.make ()) request App_error.Missing_token
    |> Lwt_main.run
  in
  assert_equal 401 (Dream.status response |> Dream.status_to_int);
  assert_equal
    (`Assoc [ ("error", `String "unauthorized"); ("code", `String "unauthorized") ])
    (Dream.body response |> Lwt_main.run |> Yojson.Safe.from_string)

let authenticated_user = { id = 42 }

let authenticate encoded =
  if String.equal encoded "valid-token" then Lwt_result.return authenticated_user
  else Lwt_result.fail App_error.Unauthorized

let authenticated_request encoded =
  Http.request ~headers:[ ("Authorization", "Token " ^ encoded) ] ()

let test_configurable_authentication_scheme _ =
  let authenticate encoded = App_effect.return encoded in
  let resolve request =
    (Authentication.scheme ~scheme:"Bearer" authenticate).required |> fun policy ->
    Authentication.resolve policy request |> Lwt_main.run
  in
  let bearer = Http.request ~headers:[ ("Authorization", "Bearer credential") ] () in
  let token = Http.request ~headers:[ ("Authorization", "Token credential") ] () in
  (match resolve bearer with
  | Ok authenticated ->
      assert_equal "credential" (Authentication.principal authenticated)
  | Error _ -> assert_failure "expected the configured Bearer scheme to resolve");
  assert_equal (Error App_error.Missing_token) (resolve token);
  (* The scheme token is case-insensitive and may be followed by several spaces. *)
  let lowercase =
    Http.request ~headers:[ ("Authorization", "bearer  credential") ] ()
  in
  (match resolve lowercase with
  | Ok authenticated ->
      assert_equal "credential" (Authentication.principal authenticated)
  | Error _ -> assert_failure "expected a lowercase scheme to resolve");
  let empty = Http.request ~headers:[ ("Authorization", "Bearer ") ] () in
  assert_equal (Error App_error.Missing_token) (resolve empty)

let test_typed_authentication_contexts _ =
  let resolve policy request = Authentication.resolve policy request |> Lwt_main.run in
  assert_equal (Ok ()) (resolve Authentication.public (Http.request ()));
  assert_equal (Ok None) (resolve (token authenticate).optional (Http.request ()));
  (match
     resolve (token authenticate).optional (authenticated_request "valid-token")
   with
  | Ok (Some context) ->
      assert_equal 42 (Authentication.principal context).id;
      assert_equal "valid-token" (Authentication.encoded_token context)
  | _ -> assert_failure "expected a valid optional authentication context");
  assert_equal (Error App_error.Unauthorized)
    (resolve (token authenticate).optional (authenticated_request "invalid-token"));
  assert_equal (Error App_error.Missing_token)
    (resolve (token authenticate).required (Http.request ()));
  match resolve (token authenticate).required (authenticated_request "valid-token") with
  | Ok context ->
      assert_equal authenticated_user (Authentication.principal context);
      assert_equal "valid-token" (Authentication.encoded_token context)
  | Error _ -> assert_failure "expected a required authentication context"

let test_projected_authentication_context _ =
  let resolve policy request = Authentication.resolve policy request |> Lwt_main.run in
  let user_id authenticated = (Authentication.principal authenticated).id in
  let projected = Authentication.map user_id (token authenticate).required in
  (* The projection reaches the handler ... *)
  assert_equal (Ok 42) (resolve projected (authenticated_request "valid-token"));
  (* ... and leaves the documented security untouched. *)
  assert_equal
    (Authentication.security (token authenticate).required)
    (Authentication.security projected);
  (* A failed authentication is reported before the projection runs. *)
  assert_equal (Error App_error.Missing_token) (resolve projected (Http.request ()));
  (* A projected policy drives a controller's handler context. *)
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun id -> `Int id)
  in
  let endpoint =
    Endpoint.implement ~auth:projected
      (Spec.get ~summary:"test" ~operation_id:"projectedAuthTest" ~response
         ~security:(Authentication.security projected)
         Route.(root / "test"))
      (fun actor () -> Lwt_result.return actor)
  in
  match (Endpoint.contract endpoint).security with
  | Api_contract.Required_token scheme -> assert_equal "TokenAuth" scheme.scheme_name
  | _ -> assert_failure "expected the projection to preserve the required token"

let test_typed_endpoint_derives_security _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:(token authenticate).required
      (Spec.get ~summary:"test" ~operation_id:"typedAuthTest" ~response
         ~security:(Authentication.security (token authenticate).required)
         Route.(root / "test"))
      (fun _ () -> Lwt_result.return ())
  in
  (match (Endpoint.contract endpoint).security with
  | Api_contract.Required_token scheme -> assert_equal "TokenAuth" scheme.scheme_name
  | _ -> assert_failure "expected a required token");
  let public_endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"typedPublicTest" ~response
         ~security:Authentication.Security.public
         Route.(root / "public"))
      (fun _ () -> Lwt_result.return ())
  in
  assert_equal Api_contract.No_security (Endpoint.contract public_endpoint).security

let test_authenticated_patch_builder _ =
  let body = json_body ~schema:(`Assoc []) ~encode:name_to_yojson name_of_yojson in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun name -> `String name)
  in
  let endpoint =
    Endpoint.implement ~auth:(token authenticate).required
      (Spec.patch ~summary:"test" ~operation_id:"authenticatedPatch" ~body ~response
         ~security:(Authentication.security (token authenticate).required)
         Route.(root / "test"))
      (fun authenticated name ->
        assert_equal authenticated_user (Authentication.principal authenticated);
        Lwt_result.return name)
  in
  let contract = Endpoint.contract endpoint in
  assert_equal `PATCH contract.meth;
  (match contract.security with
  | Api_contract.Required_token _ -> ()
  | _ -> assert_failure "expected a required token");
  let request =
    Dream.request
      ~headers:
        [ ("Authorization", "Token valid-token"); ("Content-Type", "application/json") ]
      {|{"name":"Alice"}|}
  in
  let rendered = Dream_adapter.handler endpoint request |> Lwt_main.run in
  assert_equal 200 (Dream.status rendered |> Dream.status_to_int);
  assert_equal (`String "Alice")
    (Dream.body rendered |> Lwt_main.run |> Yojson.Safe.from_string)

let test_typed_authentication_precedes_body_error _ =
  let authentication_called = ref false in
  let authenticate _encoded =
    authentication_called := true;
    Lwt_result.fail App_error.Unauthorized
  in
  let body =
    Api_codec.Request.make ~schema:(`Assoc []) ~validate:validate_name
      ~decode:name_of_yojson ~encode:name_to_yojson
  in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun _ -> `Null)
  in
  let request =
    Dream.request
      ~headers:
        [
          ("Authorization", "Token invalid-token"); ("Content-Type", "application/json");
        ]
      "{"
  in
  let endpoint =
    Endpoint.implement ~auth:(token authenticate).required
      (Spec.post ~summary:"test" ~operation_id:"authBeforeBody" ~body ~response
         ~security:(Authentication.security (token authenticate).required)
         Route.(root / "test"))
      (fun _ _ -> Lwt_result.return ())
  in
  let rendered = Dream_adapter.handler endpoint request |> Lwt_main.run in
  assert_equal 401 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "authentication must run before body decoding" !authentication_called

let article_query_request =
  let open Request_decoder.Syntax in
  let+ limit = Request_decoder.optional_query ~name:"limit" limit_codec
  and+ offset = Request_decoder.optional_query ~name:"offset" offset_codec in
  (Option.value ~default:20l limit, Option.value ~default:0l offset)

let test_request_decoder_composition _ =
  let request = Http.request ~query:[ ("limit", "10"); ("offset", "4") ] () in
  (match Request_decoder.decode article_query_request request with
  | Ok (limit, offset) ->
      assert_equal 10l limit;
      assert_equal 4l offset
  | Error _ -> assert_failure "expected valid pagination");
  assert_equal [ "limit"; "offset" ]
    (Request_decoder.parameters article_query_request
    |> List.map (fun (parameter : Api_contract.parameter) -> parameter.name))

let test_request_decoder_validation _ =
  let request = Http.request ~query:[ ("limit", "0") ] () in
  match Request_decoder.decode article_query_request request with
  | Error
      (App_error.Invalid_input
         [ { field = "limit"; message = "must be between 1 and 100" } ]) ->
      ()
  | _ -> assert_failure "expected request validation failure"

let test_request_decoder_accumulates_errors _ =
  let open Request_decoder.Syntax in
  let decoder =
    let+ limit = Request_decoder.required_query ~name:"limit" limit_codec
    and+ offset = Request_decoder.required_query ~name:"offset" offset_codec in
    (limit, offset)
  in
  match
    Request_decoder.decode decoder
      (Http.request ~query:[ ("limit", "101"); ("offset", "-1") ] ())
  with
  | Error
      (App_error.Invalid_input
         [
           { field = "limit"; message = "must be between 1 and 100" };
           { field = "offset"; message = "must be greater than or equal to 0" };
         ]) ->
      ()
  | _ -> assert_failure "expected both request errors in declaration order"

let test_required_and_repeated_query_decoders _ =
  let limit = Request_decoder.required_query ~name:"limit" Scalar_codec.int32 in
  let tags = Request_decoder.repeated_query ~name:"tag" Scalar_codec.nonempty_string in
  let request =
    Http.request ~query:[ ("limit", "12"); ("tag", "ocaml"); ("tag", "web") ] ()
  in
  assert_equal (Ok 12l) (Request_decoder.decode limit request);
  assert_equal (Ok [ "ocaml"; "web" ]) (Request_decoder.decode tags request);
  match Request_decoder.decode limit (Http.request ()) with
  | Error (App_error.Invalid_input [ { field = "limit"; message = "is required" } ]) ->
      ()
  | _ -> assert_failure "expected a missing required query error"

let test_header_decoders _ =
  let required =
    Request_decoder.required_header ~name:"X-Request-Id" Scalar_codec.int64
  in
  let optional =
    Request_decoder.optional_header ~name:"X-Trace" Scalar_codec.nonempty_string
  in
  let request =
    Http.request ~headers:[ ("X-Request-Id", "42"); ("X-Trace", " trace ") ] ()
  in
  assert_equal (Ok 42L) (Request_decoder.decode required request);
  assert_equal (Ok (Some "trace")) (Request_decoder.decode optional request);
  let parameters = Request_decoder.parameters required in
  assert_equal
    [ (`Header, true) ]
    (List.map
       (fun (parameter : Api_contract.parameter) ->
         (parameter.location, parameter.required))
       parameters)

let test_validate_with_scalar_parsers _ =
  let decoder =
    Request_decoder.succeed "81"
    |> Request_decoder.validate
         (Validation.parsed ~field:"id" (Scalar_codec.parse Scalar_codec.int64))
  in
  assert_equal (Ok 81L) (Request_decoder.decode decoder (Http.request ()));
  let invalid =
    Request_decoder.succeed "nope"
    |> Request_decoder.validate
         (Validation.parsed ~field:"id" (Scalar_codec.parse Scalar_codec.int64))
  in
  match Request_decoder.decode invalid (Http.request ()) with
  | Error (App_error.Invalid_input [ { field = "id"; message = "is invalid" } ]) -> ()
  | _ -> assert_failure "expected validate to preserve its error field"

let test_authentication_precedes_request_decoder _ =
  let decoder_called = ref false in
  let decoder =
    Request_decoder.optional_query ~name:"value" Scalar_codec.string
    |> Request_decoder.validate (fun _ ->
        decoder_called := true;
        Validation.valid ())
    |> Request_decoder.field (fun () -> None)
  in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:(token authenticate).required
      (Spec.get ~summary:"test" ~operation_id:"authBeforeRequest" ~response
         ~security:(Authentication.security (token authenticate).required)
         Route.(root / "test" /? decoder))
      (fun () _ () -> Lwt_result.return ())
  in
  let rendered =
    Dream_adapter.handler endpoint
      (Dream.request ~headers:[ ("Authorization", "Token invalid-token") ] "")
    |> Lwt_main.run
  in
  assert_equal 401 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "request decoder must not run before authentication" (not !decoder_called)

let test_request_decoder_precedes_body _ =
  let operation_called = ref false in
  let request_decoder =
    Request_decoder.optional_query ~name:"value" Scalar_codec.string
    |> Request_decoder.validate (fun _ -> Validation.invalid "value" "is invalid")
    |> Request_decoder.field (fun () -> None)
  in
  let body = json_body ~schema:(`Assoc []) ~encode:name_to_yojson name_of_yojson in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"test" ~operation_id:"requestBeforeBody" ~body ~response
         ~security:Authentication.Security.public
         Route.(root / "test" /? request_decoder))
      (fun () _ _ ->
        operation_called := true;
        Lwt_result.return ())
  in
  let request = Dream.request ~headers:[ ("Content-Type", "application/json") ] "{" in
  let rendered = Dream_adapter.handler endpoint request |> Lwt_main.run in
  assert_equal 422 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "operation must not run after request decoding fails"
    (not !operation_called)

let test_body_validation_precedes_operation _ =
  let operation_called = ref false in
  let body =
    Api_codec.Request.make ~schema:(`Assoc []) ~validate:validate_name
      ~decode:name_of_yojson ~encode:name_to_yojson
  in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"test" ~operation_id:"validationBeforeOperation" ~body
         ~response ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ _ ->
        operation_called := true;
        Lwt_result.return ())
  in
  let request =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] {|{"name":"   "}|}
  in
  let rendered = Dream_adapter.handler endpoint request |> Lwt_main.run in
  assert_equal 422 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "operation must not run after body validation fails"
    (not !operation_called)

let test_policy_drives_errors_and_documentation _ =
  let responder_called = ref false in
  let request_responder_called = ref false in
  let error_body _error =
    responder_called := true;
    `Null
  in
  let request_error_body _error =
    request_responder_called := true;
    `Null
  in
  let documented_error =
    Response.documented ~status:"418" ~description:"Policy error" ()
  in
  let policy =
    Error_policy.make ~error_responses:[ documented_error ] ~error_body
      ~error_status:(fun _ -> Dream.int_to_status 418)
      ~request_error_body
      ~request_error_status:(fun _ -> Dream.int_to_status 419)
      ()
  in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~policy ~summary:"test" ~operation_id:"policyTest" ~response
         ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ () -> Lwt_result.fail App_error.Unauthorized)
  in
  let rendered = Dream_adapter.handler endpoint (Dream.request "") |> Lwt_main.run in
  assert_equal 418 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "policy responder must handle application errors" !responder_called;
  assert_equal [ "200"; "418" ]
    ((Endpoint.contract endpoint).responses
    |> List.map (fun (response : Api_contract.response) -> response.status));
  let body = json_body ~schema:(`Assoc []) ~encode:name_to_yojson name_of_yojson in
  let body_endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~policy ~summary:"test" ~operation_id:"requestPolicyTest" ~body
         ~response ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ _ -> Lwt_result.return ())
  in
  let malformed = Dream.request ~headers:[ ("Content-Type", "application/json") ] "{" in
  let rendered = Dream_adapter.handler body_endpoint malformed |> Lwt_main.run in
  assert_equal 419 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "policy request responder must handle request errors"
    !request_responder_called

let test_handler_exception_uses_error_policy _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let status endpoint =
    Dream_adapter.handler endpoint (Dream.request "") |> Lwt_main.run |> fun rendered ->
    (Dream.status rendered |> Dream.status_to_int, Dream.body rendered |> Lwt_main.run)
  in
  let raising =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"raisingHandler" ~response
         ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ () -> failwith "boom")
  in
  assert_equal
    (500, {|{"error":"internal server error","code":"internal_error"}|})
    (status raising);
  (* A rejected promise is handled the same way as a synchronous exception. *)
  let rejecting =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"rejectingHandler" ~response
         ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ () -> Lwt.fail (Failure "boom"))
  in
  assert_equal 500 (fst (status rejecting));
  (* The endpoint's own policy renders the failure and sees the operation label. *)
  let captured = ref None in
  let error_body error =
    captured := Some error;
    `Null
  in
  let policy_endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get
         ~policy:
           (Error_policy.make ~error_body
              ~error_status:(fun _ -> Dream.int_to_status 418)
              ())
         ~summary:"test" ~operation_id:"policyRaisingHandler" ~response
         ~security:Authentication.Security.public
         Route.(root / "test"))
      (fun _ () -> failwith "boom")
  in
  assert_equal 418 (fst (status policy_endpoint));
  match !captured with
  | Some
      (App_error.Infrastructure_failure
         { component = "handler"; operation = "policyRaisingHandler"; kind; diagnostic })
    ->
      assert_equal App_error.Unexpected kind;
      assert_equal {|Failure("boom")|} diagnostic
  | _ -> assert_failure "expected the policy responder to receive the failure"

(* Tags are an endpoint argument: given, they are documented as written; omitted, the
   operation has none. *)
let test_tags_are_documented _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint ?tags operation_id =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ?tags ~operation_id ~response ~security:Authentication.Security.public
         Route.(root / operation_id))
      (fun () () -> App_effect.return ())
  in
  assert_equal [ "Items"; "Admin" ]
    (Endpoint.contract (endpoint ~tags:[ "Items"; "Admin" ] "tagged")).tags;
  assert_equal [] (Endpoint.contract (endpoint "untagged")).tags

(* A deferred endpoint is a spec before it is a handler: the contract is read with
   nothing wired, and binding it supplies the policy and the service together. *)
let test_deferred_endpoint_binds_its_dependencies _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun greeting ->
        `String greeting)
  in
  let spec security =
    Spec.get ~operation_id:"greet" ~response ~security Route.(root / "greet")
  in
  let greet greeting () () = App_effect.return greeting in
  let deferred =
    Endpoint.defer
      (spec Authentication.Security.public)
      ~auth:(fun () -> Authentication.public)
      greet
  in
  (match Endpoint.spec deferred with
  | Spec.Any spec -> assert_equal "greet" (Spec.contract spec).operation_id);
  let body endpoint =
    (Endpoint.handle endpoint (Http.request ()) |> Lwt_main.run).Http.body
  in
  assert_equal ~printer:Fun.id {|"hello"|}
    (body (Endpoint.bind ~auth:() "hello" deferred));
  (* The dependencies can be read out of larger ones. *)
  let widened = Endpoint.contramap ~auth:fst String.uppercase_ascii deferred in
  assert_equal ~printer:Fun.id {|"HELLO"|}
    (body (Endpoint.bind ~auth:((), 1) "hello" widened));
  (* Binding checks the policy against the spec, as [implement] does. *)
  let mismatched =
    Endpoint.defer
      (spec (Authentication.security (token authenticate).required))
      ~auth:(fun () -> Authentication.public)
      greet
  in
  match Endpoint.bind ~auth:() "hello" mismatched with
  | exception Invalid_argument _ -> ()
  | _ -> assert_failure "a policy that does not document the spec's security must fail"

let test_typed_route_derives_pattern_and_parameters _ =
  let id = Route.param ~name:"id" ~description:"Item" Scalar_codec.int64 in
  let note = Route.param ~name:"note" Scalar_codec.int64 in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun value -> `String value)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"typedRoute" ~response
         ~security:Authentication.Security.public
         Route.(root / "items" /: id / "notes" /: note))
      (fun id note _ () -> Lwt_result.return (Printf.sprintf "%Ld:%Ld" id note))
  in
  let contract = Endpoint.contract endpoint in
  assert_equal "/items/:id/notes/:note" contract.path;
  assert_equal
    [ ("id", `Path, true, Some "Item"); ("note", `Path, true, None) ]
    (List.map
       (fun (parameter : Api_contract.parameter) ->
         (parameter.name, parameter.location, parameter.required, parameter.description))
       contract.parameters);
  let router = Dream.router (Dream_adapter.routes [ endpoint ]) in
  let call target =
    let rendered = router (Dream.request ~target "") |> Lwt_main.run in
    (Dream.status rendered |> Dream.status_to_int, Dream.body rendered |> Lwt_main.run)
  in
  assert_equal (200, {|"42:7"|}) (call "/items/42/notes/7");
  (* Every invalid path parameter is reported, labelled with its name. *)
  assert_equal
    ( 422,
      {|{"error":"id is invalid, note is invalid","code":"invalid_input","details":[{"field":"id","message":"is invalid"},{"field":"note","message":"is invalid"}]}|}
    )
    (call "/items/nope/notes/nah")

(* A target rendered by [Route.format] reaches Dream's router and decodes back to the
   same arguments, so its percent-encoding matches Dream's decoding. *)
let test_format_targets_reach_dream _ =
  let slug = Route.param ~name:"slug" Scalar_codec.string in
  let tag = Request_decoder.optional_query ~name:"tag" Scalar_codec.string in
  let route () = Route.(root / "pages" /: slug /? tag) in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun (slug, tag) ->
        `List
          [ `String slug; (match tag with Some tag -> `String tag | None -> `Null) ])
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~operation_id:"echoPage" ~response
         ~security:Authentication.Security.public (route ()))
      (fun slug tag () () -> Lwt_result.return (slug, tag))
  in
  let router = Dream.router (Dream_adapter.routes [ endpoint ]) in
  let call slug tag =
    let (target : Route.target) = Route.format (route ()) Fun.id slug tag in
    let target =
      match target.query with
      | [] -> target.path
      | query -> target.path ^ "?" ^ Dream.to_form_urlencoded query
    in
    router (Dream.request ~target "")
    |> Lwt_main.run |> Dream.body |> Lwt_main.run |> Yojson.Safe.from_string
  in
  List.iter
    (fun (slug, tag) ->
      assert_equal ~printer:Yojson.Safe.to_string
        (`List
           [ `String slug; (match tag with Some tag -> `String tag | None -> `Null) ])
        (call slug tag))
    [
      ("intro", None);
      ("a b", Some "x y");
      ("a/b?c#d%e+f", Some "&=+");
      ("caf\xc3\xa9", Some "");
    ]

let test_route_and_query_errors_accumulate _ =
  let id = Route.param ~name:"id" Scalar_codec.int64 in
  let limit = Request_decoder.required_query ~name:"limit" Scalar_codec.int32 in
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun _ -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"routeAndQuery" ~response
         ~security:Authentication.Security.public
         Route.(root / "items" /: id /? limit))
      (fun _id _ _ () -> Lwt_result.return ())
  in
  assert_equal [ "id"; "limit" ]
    ((Endpoint.contract endpoint).parameters
    |> List.map (fun (parameter : Api_contract.parameter) -> parameter.name));
  let router = Dream.router (Dream_adapter.routes [ endpoint ]) in
  let rendered = router (Dream.request ~target:"/items/nope" "") |> Lwt_main.run in
  assert_equal 422 (Dream.status rendered |> Dream.status_to_int);
  assert_equal
    {|{"error":"id is invalid, limit is required","code":"invalid_input","details":[{"field":"id","message":"is invalid"},{"field":"limit","message":"is required"}]}|}
    (Dream.body rendered |> Lwt_main.run)

let test_route_segments_are_validated _ =
  let rejected segment =
    match Route.(root / segment) with
    | exception Invalid_argument _ -> ()
    | _ -> assert_failure (Printf.sprintf "segment %S should be rejected" segment)
  in
  rejected "";
  rejected "a/b";
  rejected ":slug";
  let id = Route.param ~name:"id" Scalar_codec.int64 in
  (match Route.(root / "a" /: id / "b" /: id) with
  | exception Invalid_argument _ -> ()
  | _ -> assert_failure "a repeated route parameter name should be rejected");
  assert_equal "/" (Route.pattern Route.root);
  assert_equal "/api/tags" Route.(pattern (root / "api" / "tags"))

let test_duplicate_routes_and_operation_ids_are_rejected _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint ~operation_id route =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id ~response
         ~security:Authentication.Security.public route) (fun _ () ->
        Lwt_result.return ())
  in
  let rejected fragment endpoints =
    match Dream_adapter.routes endpoints with
    | exception Invalid_argument message ->
        assert_bool
          (Printf.sprintf "expected %S in %S" fragment message)
          (Str.string_match (Str.regexp_string fragment) message 0)
    | _ -> assert_failure ("expected rejection for " ^ fragment)
  in
  ignore
    (Dream_adapter.routes
       [
         endpoint ~operation_id:"a" Route.(root / "a");
         endpoint ~operation_id:"b" Route.(root / "b");
       ]);
  rejected "duplicate route"
    [
      endpoint ~operation_id:"a" Route.(root / "same");
      endpoint ~operation_id:"b" Route.(root / "same");
    ];
  rejected "duplicate operation id"
    [
      endpoint ~operation_id:"same" Route.(root / "a");
      endpoint ~operation_id:"same" Route.(root / "b");
    ];
  match
    Endpoint.contracts
      [
        endpoint ~operation_id:"same" Route.(root / "a");
        endpoint ~operation_id:"same" Route.(root / "b");
      ]
  with
  | exception Invalid_argument _ -> ()
  | _ -> assert_failure "contracts must apply the same uniqueness check"

let test_duplicate_parameters_are_rejected _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let id = Route.param ~name:"id" Scalar_codec.int64 in
  let query_id = Request_decoder.optional_query ~name:"id" Scalar_codec.int64 in
  (* The same name in two locations is legal. *)
  ignore
    (Endpoint.implement ~auth:Authentication.public
       (Spec.get ~summary:"test" ~operation_id:"distinctLocations" ~response
          ~security:Authentication.Security.public
          Route.(root / "items" /: id /? query_id))
       (fun _id _ _ () -> Lwt_result.return ()));
  let twice =
    let open Request_decoder.Syntax in
    let ignored = Request_decoder.field (fun () -> None) query_id in
    let+ _ = ignored and+ _ = ignored in
    ()
  in
  match
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"test" ~operation_id:"sameLocation" ~response
         ~security:Authentication.Security.public
         Route.(root / "items" /? twice))
      (fun () _ () -> Lwt_result.return ())
  with
  | exception Invalid_argument message ->
      assert_bool "message names the endpoint"
        (String.starts_with ~prefix:"endpoint sameLocation" message)
  | _ -> assert_failure "two query parameters of one name should be rejected"

let test_public_endpoints_do_not_document_authentication_errors _ =
  let response =
    json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let statuses endpoint =
    (Endpoint.contract endpoint).responses
    |> List.map (fun (response : Api_contract.response) -> response.status)
  in
  let build ~auth ~operation_id =
    Endpoint.implement ~auth
      (Spec.get ~summary:"test" ~operation_id ~response ~policy:(Error_policy.make ())
         ~security:(Authentication.security auth)
         Route.(root / "test"))
      (fun _ () -> Lwt_result.return ())
  in
  assert_equal
    [ "200"; "404"; "409"; "422"; "500"; "503" ]
    (statuses (build ~auth:Authentication.public ~operation_id:"public"));
  assert_equal
    [ "200"; "401"; "403"; "404"; "409"; "422"; "500"; "503" ]
    (statuses (build ~auth:(token authenticate).required ~operation_id:"required"));
  assert_equal
    [ "200"; "401"; "403"; "404"; "409"; "422"; "500"; "503" ]
    (statuses (build ~auth:(token authenticate).optional ~operation_id:"optional"))

let test_no_content_headers _ =
  let headers = [ Response.header ~name:"X-Resource" ~value:(fun _ -> "cleared") () ] in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Clear" ~operation_id:"clearItems"
         ~body:Api_codec.Request.no_body
         ~response:(Response.no_content ~headers ())
         ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ () -> Lwt_result.return ())
  in
  let rendered =
    Dream_adapter.handler endpoint (Dream.request ~method_:`POST "") |> Lwt_main.run
  in
  assert_equal 204 (Dream.status rendered |> Dream.status_to_int);
  assert_equal "" (Lwt_main.run (Dream.body rendered));
  assert_equal (Some "cleared") (Dream.header rendered "X-Resource");
  let success =
    (Endpoint.contract endpoint).responses
    |> List.find (fun (response : Api_contract.response) -> response.status = "204")
  in
  assert_equal [ "X-Resource" ]
    (List.map
       (fun (header : Api_contract.response_header) -> header.header_name)
       success.headers)

let test_json_response_headers _ =
  let headers =
    [ Response.header ~name:"Cache-Control" ~value:(fun _ -> "no-store") () ]
  in
  let response =
    json_response ~headers ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Cache" ~operation_id:"cache" ~response
         ~security:Authentication.Security.public
         Route.(root / "cache"))
      (fun _ () -> Lwt_result.return ())
  in
  let rendered = Dream_adapter.handler endpoint (Dream.request "") |> Lwt_main.run in
  assert_equal (Some "no-store") (Dream.header rendered "Cache-Control");
  let success =
    (Endpoint.contract endpoint).responses
    |> List.find (fun (response : Api_contract.response) -> response.status = "200")
  in
  assert_equal [ "Cache-Control" ]
    (List.map
       (fun (header : Api_contract.response_header) -> header.header_name)
       success.headers)

let test_optional_request_body _ =
  let body =
    Api_codec.Request.make ~validate:Validation.valid
      ~schema:(`Assoc [ ("type", `String "object") ])
      ~decode:name_of_yojson ~encode:name_to_yojson
  in
  let response =
    json_response ~description:"Name" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let seen = ref None in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Note" ~operation_id:"note"
         ~body:(Api_codec.Request.optional body)
         ~response ~security:Authentication.Security.public
         Route.(root / "notes"))
      (fun _ body ->
        seen := body;
        Lwt_result.return ())
  in
  let run ?json () =
    let request =
      match json with
      | None -> Dream.request ~method_:`POST ""
      | Some json ->
          Dream.request ~method_:`POST
            ~headers:[ ("Content-Type", "application/json") ]
            json
    in
    Dream_adapter.handler endpoint request |> Lwt_main.run
  in
  let absent = run () in
  assert_equal `OK (Dream.status absent);
  assert_equal None !seen;
  let present = run ~json:{|{"name":"x"}|} () in
  assert_equal `OK (Dream.status present);
  assert_equal (Some "x") !seen;
  let malformed = run ~json:"{" () in
  assert_equal `Bad_Request (Dream.status malformed);
  match (Endpoint.contract endpoint).request_body with
  | Some { Api_contract.required = false; _ } -> ()
  | _ -> assert_failure "optional request body must be documented as not required"

(* A [no_body] endpoint never reads the request, so even malformed JSON reaches the
   handler, and the operation documents neither a body nor the request-error statuses
   that reading one could produce. *)
let test_no_body _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Clear" ~operation_id:"clearItems"
         ~body:Api_codec.Request.no_body ~response:(Response.no_content ())
         ~security:Authentication.Security.public
         Route.(root / "items" / "clear"))
      (fun _ () -> Lwt_result.return ())
  in
  let rendered =
    Dream_adapter.handler endpoint
      (Dream.request ~method_:`POST
         ~headers:[ ("Content-Type", "application/json") ]
         "{")
    |> Lwt_main.run
  in
  assert_equal `No_Content (Dream.status rendered);
  let contract = Endpoint.contract endpoint in
  assert_equal None contract.request_body;
  assert_bool "no request-error statuses"
    (not
       (List.exists
          (fun (response : Api_contract.response) -> response.status = "400")
          contract.responses));
  assert_raises
    (Invalid_argument "Api_codec.Request.optional: no_body has no body to omit")
    (fun () -> Api_codec.Request.optional Api_codec.Request.no_body)

let test_codec_primitives _ =
  let parse codec value = Scalar_codec.parse codec value in
  assert_equal (Ok 3) (parse Scalar_codec.int "3");
  assert_equal (Ok 1.5) (parse Scalar_codec.float "1.5");
  assert_equal (Ok true) (parse Scalar_codec.bool "true");
  assert_equal (Ok false) (parse Scalar_codec.bool "FALSE");
  assert_equal (Ok true) (parse Scalar_codec.bool "1");
  assert_bool "invalid boolean" (Result.is_error (parse Scalar_codec.bool "yes"));
  let uuid = "123e4567-e89b-42d3-a456-426614174000" in
  assert_equal (Ok uuid) (parse Scalar_codec.uuid uuid);
  assert_bool "invalid uuid" (Result.is_error (parse Scalar_codec.uuid "not-a-uuid"));
  assert_equal (Ok Ptime.epoch) (parse Scalar_codec.date "1970-01-01");
  assert_equal (Ok Ptime.epoch) (parse Scalar_codec.date_time "1970-01-01T00:00:00Z");
  assert_bool "invalid date" (Result.is_error (parse Scalar_codec.date "1970-13-01"));
  let kind =
    Scalar_codec.enumeration
      ~print:(function 1 -> "draft" | _ -> "published")
      [ 1; 2 ]
  in
  assert_equal (Ok 1) (parse kind "draft");
  assert_bool "invalid enumeration member" (Result.is_error (parse kind "other"));
  assert_equal
    (`List [ `String "draft"; `String "published" ])
    (assoc "enum" (Scalar_codec.schema kind));
  assert_equal (`String "uuid") (assoc "format" (Scalar_codec.schema Scalar_codec.uuid))

let test_codec_or_else _ =
  let codec =
    Scalar_codec.or_else Scalar_codec.int
      (Scalar_codec.map String.length
         (fun length -> String.make length 'x')
         Scalar_codec.nonempty_string)
  in
  assert_equal (Ok 3) (Scalar_codec.parse codec "3");
  assert_equal (Ok 3) (Scalar_codec.parse codec "abc");
  assert_bool "neither alternative accepts a blank"
    (Result.is_error (Scalar_codec.parse codec "  "));
  assert_equal
    (`List
       [ `Assoc [ ("type", `String "integer") ]; `Assoc [ ("type", `String "string") ] ])
    (assoc "anyOf" (Scalar_codec.schema codec))

let test_request_decoder_default _ =
  let decoder =
    let open Request_decoder.Syntax in
    let+ limit =
      Request_decoder.default 20l
        (Request_decoder.optional_query ~name:"limit" Scalar_codec.int32)
    in
    limit
  in
  let decode query = Request_decoder.decode decoder (Http.request ~query ()) in
  assert_equal (Ok 20l) (decode []);
  assert_equal (Ok 5l) (decode [ ("limit", "5") ]);
  match Request_decoder.parameters decoder with
  | [ (parameter : Api_contract.parameter) ] -> assert_equal false parameter.required
  | _ -> assert_failure "expected one optional parameter"

let test_derived_response_headers _ =
  let headers =
    [
      Response.header ~name:"Location" ~description:"Created item"
        ~value:(fun value -> "/items/" ^ value)
        ();
      Response.header ~name:"ETag" ~value:(fun value -> "\"" ^ value ^ "\"") ();
    ]
  in
  let response =
    json_response ~status:`Created ~headers ~description:"Item"
      ~schema:(`Assoc [ ("type", `String "string") ])
      (fun value -> `String value)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Create" ~operation_id:"createItem"
         ~body:(json_body ~schema:(`Assoc []) ~encode:name_to_yojson name_of_yojson)
         ~response ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ body -> Lwt_result.return body)
  in
  let created =
    Dream_adapter.handler endpoint
      (Dream.request ~method_:`POST
         ~headers:[ ("Content-Type", "application/json") ]
         {|{"name":"42"}|})
    |> Lwt_main.run
  in
  assert_equal (Some "/items/42") (Dream.header created "Location");
  assert_equal (Some "\"42\"") (Dream.header created "ETag");
  let success =
    (Endpoint.contract endpoint).responses
    |> List.find (fun (response : Api_contract.response) -> response.status = "201")
  in
  assert_equal [ "Location"; "ETag" ]
    (List.map
       (fun (header : Api_contract.response_header) -> header.header_name)
       success.headers)

let test_default_summary_and_response_description _ =
  let codec =
    Api_codec.Response.make
      ~schema:
        (`Assoc
           [
             ("type", `String "object");
             ("properties", `Assoc [ ("id", `Assoc [ ("type", `String "string") ]) ]);
             ("x-component-name", `String "Widget");
           ])
      ~encode:(fun value -> `String value)
      ~decode:(function `String value -> Ok value | _ -> Error "expected a string")
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~operation_id:"listWidgets" ~response:(Response.json codec)
         ~security:Authentication.Security.public
         Route.(root / "widgets"))
      (fun _ () -> Lwt_result.return "ok")
  in
  let contract = Endpoint.contract endpoint in
  assert_equal "List widgets" contract.summary;
  match
    List.find_opt
      (fun (response : Api_contract.response) -> response.status = "200")
      contract.responses
  with
  | Some response -> assert_equal "Widget" response.description
  | None -> assert_failure "expected a 200 response"

let test_response_description_defaults_to_component _ =
  let codec =
    Api_codec.Response.make
      ~schema:
        (`Assoc [ ("type", `String "string"); ("x-component-name", `String "Widget") ])
      ~encode:(fun value -> `String value)
      ~decode:(function `String value -> Ok value | _ -> Error "expected a string")
  in
  let body =
    Api_codec.Request.make ~validate:Validation.valid
      ~schema:(`Assoc [ ("type", `String "string") ])
      ~decode:(fun json -> Ok json)
      ~encode:Fun.id
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~operation_id:"createWidget" ~body
         ~response:(Response.json ~status:`Created codec)
         ~security:Authentication.Security.public
         Route.(root / "widgets"))
      (fun _ _ -> Lwt_result.return "created")
  in
  let contract = Endpoint.contract endpoint in
  match
    List.find_opt
      (fun (response : Api_contract.response) -> response.status = "201")
      contract.responses
  with
  | Some response -> assert_equal "Widget" response.description
  | None -> assert_failure "expected a 201 response"

let suite =
  "endpoint"
  >::: [
         "public endpoints do not document authentication errors"
         >:: test_public_endpoints_do_not_document_authentication_errors;
         "duplicate parameters are rejected" >:: test_duplicate_parameters_are_rejected;
         "default summary and response description"
         >:: test_default_summary_and_response_description;
         "response description defaults to the component"
         >:: test_response_description_defaults_to_component;
         "duplicate routes and operation ids are rejected"
         >:: test_duplicate_routes_and_operation_ids_are_rejected;
         "tags are documented" >:: test_tags_are_documented;
         "deferred endpoint binds its dependencies"
         >:: test_deferred_endpoint_binds_its_dependencies;
         "typed route derives pattern and parameters"
         >:: test_typed_route_derives_pattern_and_parameters;
         "route and query errors accumulate" >:: test_route_and_query_errors_accumulate;
         "route segments are validated" >:: test_route_segments_are_validated;
         "handler exception uses error policy"
         >:: test_handler_exception_uses_error_policy;
         "malformed JSON" >:: test_malformed_json;
         "invalid input" >:: test_invalid_input;
         "valid input" >:: test_valid_input;
         "unsupported media type" >:: test_unsupported_media_type;
         "payload too large" >:: test_payload_too_large;
         "configured body limit" >:: test_configured_body_limit;
         "Dream body limit" >:: test_dream_body_limit;
         "missing token" >:: test_missing_token;
         "configurable authentication scheme"
         >:: test_configurable_authentication_scheme;
         "typed authentication contexts" >:: test_typed_authentication_contexts;
         "projected authentication context" >:: test_projected_authentication_context;
         "typed endpoint derives security" >:: test_typed_endpoint_derives_security;
         "authenticated PATCH builder" >:: test_authenticated_patch_builder;
         "typed authentication precedes body error"
         >:: test_typed_authentication_precedes_body_error;
         "request decoder composition" >:: test_request_decoder_composition;
         "request decoder validation" >:: test_request_decoder_validation;
         "request decoder accumulates errors"
         >:: test_request_decoder_accumulates_errors;
         "required and repeated queries" >:: test_required_and_repeated_query_decoders;
         "header decoders" >:: test_header_decoders;
         "validate with scalar parsers" >:: test_validate_with_scalar_parsers;
         "authentication precedes request decoder"
         >:: test_authentication_precedes_request_decoder;
         "request decoder precedes body" >:: test_request_decoder_precedes_body;
         "body validation precedes operation"
         >:: test_body_validation_precedes_operation;
         "policy drives errors and documentation"
         >:: test_policy_drives_errors_and_documentation;
         "no content headers" >:: test_no_content_headers;
         "json response headers" >:: test_json_response_headers;
         "derived response headers" >:: test_derived_response_headers;
         "optional request body" >:: test_optional_request_body;
         "no body" >:: test_no_body;
         "codec primitives" >:: test_codec_primitives;
         "codec or_else" >:: test_codec_or_else;
         "format targets reach Dream" >:: test_format_targets_reach_dream;
         "request decoder default" >:: test_request_decoder_default;
       ]

let () = run_test_tt_main suite
