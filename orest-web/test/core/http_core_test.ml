(* The endpoint pipeline over literal [Http] requests: path, query, authentication,
   body, errors, and the exception boundary, with no server in the build. *)

open OUnit2

let item_id = Route.param ~name:"id" Scalar_codec.int64

let verbose =
  Request_decoder.default false
    (Request_decoder.optional_query ~name:"verbose" Scalar_codec.bool)

let item_codec =
  Api_codec.Response.make
    ~decode:(function
      | `Assoc [ ("id", `Int id); ("verbose", `Bool verbose) ] ->
          Ok (Int64.of_int id, verbose)
      | _ -> Error "expected an item")
    ~encode:(fun (id, verbose) ->
      `Assoc [ ("id", `Int (Int64.to_int id)); ("verbose", `Bool verbose) ])
    ~schema:(`Assoc [ ("type", `String "object") ])

let get_item =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"getItem" ~response:(Response.json item_codec)
       ~security:Authentication.Security.public
       Route.(root / "items" /: item_id /? verbose))
    (fun id verbose () () -> App_effect.return (id, verbose))

let name_of_yojson = function
  | `Assoc [ ("name", `String name) ] -> Ok name
  | _ -> Error "expected {\"name\": string}"

let name_to_yojson name = `Assoc [ ("name", `String name) ]

let created_codec =
  Api_codec.Response.make ~decode:name_of_yojson
    ~encode:(fun name -> `Assoc [ ("name", `String name) ])
    ~schema:(`Assoc [ ("type", `String "object") ])

let scheme =
  Authentication.bearer (fun token ->
      if String.equal token "secret" then App_effect.return "alice"
      else App_effect.fail App_error.Unauthorized)

let create_item =
  Endpoint.implement ~auth:scheme.required
    (Spec.post ~operation_id:"createItem"
       ~body:
         (Api_codec.Request.make ~decode:name_of_yojson ~encode:name_to_yojson
            ~validate:(fun name ->
              if String.equal name "" then Validation.invalid "name" "can't be blank"
              else Validation.valid name)
            ~schema:(`Assoc []))
       ~response:(Response.json ~status:`Created created_codec)
       ~security:(Authentication.security scheme.required)
       Route.(root / "items"))
    (fun _actor name -> App_effect.return name)

let failing =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"failing" ~response:(Response.json created_codec)
       ~security:Authentication.Security.public
       Route.(root / "failing"))
    (fun () () -> raise Not_found)

let handle endpoint request : Http.response =
  Endpoint.handle endpoint request |> Lwt_main.run

let json (response : Http.response) = Yojson.Safe.from_string response.body
let status (response : Http.response) = Http.status_to_int response.status

let code response =
  match json response with
  | `Assoc fields -> (
      match List.assoc_opt "code" fields with Some (`String code) -> code | _ -> "")
  | _ -> ""

let json_request ?(headers = []) ?body_limit body =
  Http.request
    ~headers:(("Content-Type", "application/json") :: headers)
    ?body_limit ~body:(Http.string_body body) ()

let bearer = [ ("Authorization", "Bearer secret") ]

let test_path_and_query _ =
  let response =
    handle get_item
      (Http.request ~path_params:[ ("id", "7") ] ~query:[ ("verbose", "true") ] ())
  in
  assert_equal ~printer:string_of_int 200 (status response);
  assert_equal (`Assoc [ ("id", `Int 7); ("verbose", `Bool true) ]) (json response);
  assert_equal (Some "application/json")
    (List.assoc_opt "Content-Type" response.headers)

let test_invalid_inputs_are_reported_together _ =
  let response =
    handle get_item
      (Http.request ~path_params:[ ("id", "x") ] ~query:[ ("verbose", "maybe") ] ())
  in
  assert_equal ~printer:string_of_int 422 (status response);
  match json response with
  | `Assoc fields -> (
      match List.assoc_opt "details" fields with
      | Some (`List details) ->
          assert_equal ~printer:string_of_int 2 (List.length details)
      | _ -> assert_failure "expected validation details")
  | _ -> assert_failure "expected an error object"

let test_authentication_and_body _ =
  assert_equal 401 (status (handle create_item (json_request {|{"name":"a"}|})));
  let created = handle create_item (json_request ~headers:bearer {|{"name":"a"}|}) in
  assert_equal ~printer:string_of_int 201 (status created);
  assert_equal (`Assoc [ ("name", `String "a") ]) (json created);
  let blank = handle create_item (json_request ~headers:bearer {|{"name":""}|}) in
  assert_equal 422 (status blank);
  assert_equal "invalid_input" (code blank)

let test_body_limit_comes_from_the_request _ =
  let oversized =
    handle create_item (json_request ~headers:bearer ~body_limit:4 {|{"name":"a"}|})
  in
  assert_equal ~printer:string_of_int 413 (status oversized);
  assert_equal "payload_too_large" (code oversized)

let test_exception_boundary _ =
  let response = handle failing (Http.request ()) in
  assert_equal ~printer:string_of_int 500 (status response);
  assert_equal "internal_error" (code response)

(* ---- The client direction: Route.format and Request_decoder.encode ---- *)

type search = { owner : string option; label : string option; limit : int }

(* Two fields share a type, so only a round trip can tell their getters apart. *)
let search =
  let open Request_decoder.Syntax in
  let+ owner =
    Request_decoder.optional_query ~name:"owner" Scalar_codec.string
    |> Request_decoder.field (fun s -> s.owner)
  and+ label =
    Request_decoder.optional_query ~name:"label" Scalar_codec.string
    |> Request_decoder.field (fun s -> s.label)
  and+ limit =
    Request_decoder.default 20
      (Request_decoder.optional_query ~name:"limit" Scalar_codec.int)
    |> Request_decoder.field (fun s -> s.limit)
  in
  { owner; label; limit }

let swapped =
  let open Request_decoder.Syntax in
  let+ owner =
    Request_decoder.optional_query ~name:"owner" Scalar_codec.string
    |> Request_decoder.field (fun s -> s.label)
  and+ label =
    Request_decoder.optional_query ~name:"label" Scalar_codec.string
    |> Request_decoder.field (fun s -> s.owner)
  and+ limit =
    Request_decoder.default 20
      (Request_decoder.optional_query ~name:"limit" Scalar_codec.int)
    |> Request_decoder.field (fun s -> s.limit)
  in
  { owner; label; limit }

let request_of_inputs inputs =
  let at location =
    List.filter_map
      (fun (where, name, value) ->
        if where = location then Some (name, value) else None)
      inputs
  in
  Http.request ~query:(at `Query) ~headers:(at `Header) ()

let round_trip decoder value =
  Request_decoder.decode decoder
    (request_of_inputs (Request_decoder.encode decoder value))

let test_query_round_trip _ =
  List.iter
    (fun value -> assert_equal (Ok value) (round_trip search value))
    [
      { owner = None; label = None; limit = 20 };
      { owner = Some "ada"; label = Some "a b&c=d"; limit = 1 };
      { owner = Some ""; label = None; limit = -5 };
    ];
  (* The same test catches a getter attached to the wrong field of the same type. *)
  let value = { owner = Some "ada"; label = Some "draft"; limit = 3 } in
  assert_bool "a swapped getter must not round-trip"
    (round_trip swapped value <> Ok value)

(* A router's half of the contract: match [path] against [pattern], percent-decoding
   each parameter segment. *)
let percent_decode segment =
  let buffer = Buffer.create (String.length segment) in
  let rec go index =
    if index < String.length segment then
      if segment.[index] = '%' && index + 2 < String.length segment then begin
        Buffer.add_char buffer
          (Char.chr (int_of_string ("0x" ^ String.sub segment (index + 1) 2)));
        go (index + 3)
      end
      else begin
        Buffer.add_char buffer segment.[index];
        go (index + 1)
      end
  in
  go 0;
  Buffer.contents buffer

let match_path pattern path =
  List.combine (String.split_on_char '/' pattern) (String.split_on_char '/' path)
  |> List.filter_map (fun (expected, actual) ->
      if String.starts_with ~prefix:":" expected then
        Some (String.sub expected 1 (String.length expected - 1), percent_decode actual)
      else begin
        assert_equal ~printer:Fun.id expected actual;
        None
      end)

let slug = Route.param ~name:"slug" Scalar_codec.string
let trace = Request_decoder.required_header ~name:"X-Trace" Scalar_codec.int64
let project route = Route.scope Route.(root / "projects" /: item_id) route

(* [format] and [apply] agree: the target a client renders, matched by a router, gives
   the handler exactly the arguments the client passed. The route is a [unit ->]
   function because its two uses instantiate its result type differently. *)
let test_format_and_apply_agree _ =
  let route () = project Route.(root / "pages" /: slug /? search /? trace) in
  let call project slug search trace =
    Route.format (route ())
      (fun (target : Route.target) ->
        let request =
          Http.request
            ~path_params:(match_path (Route.pattern (route ())) target.path)
            ~query:target.query ~headers:target.headers ()
        in
        Route.apply (route ()) request (fun project slug search trace ->
            (project, slug, search, trace)))
      project slug search trace
  in
  List.iter
    (fun ((project, slug, search, trace) as arguments) ->
      assert_equal (Ok arguments) (call project slug search trace))
    [
      (7L, "intro", { owner = None; label = None; limit = 20 }, 1L);
      (-1L, "a b/c?d#e%f", { owner = Some "x y"; label = Some "&"; limit = 0 }, 42L);
      (Int64.max_int, "caf\xc3\xa9", { owner = None; label = Some ""; limit = 5 }, 0L);
    ];
  let target =
    Route.format (route ()) Fun.id 7L "a b"
      { owner = None; label = None; limit = 20 }
      9L
  in
  assert_equal ~printer:Fun.id "/projects/7/pages/a%20b" target.path;
  assert_equal [ ("limit", "20") ] target.query;
  assert_equal [ ("X-Trace", "9") ] target.headers

(* The spec documents the security and the policy enforces it; a pair that disagree
   would make the contract lie, so implementing one is refused. *)
let test_security_must_match _ =
  let spec () =
    Spec.get ~security:Authentication.Security.public ~operation_id:"mismatch"
      ~response:(Response.no_content ())
      Route.(root / "mismatch")
  in
  assert_raises
    (Invalid_argument
       "endpoint mismatch: the authentication policy does not match the spec's security")
    (fun () ->
      Endpoint.implement (spec ()) ~auth:scheme.required (fun _ () ->
          App_effect.return ()));
  ignore
    (Endpoint.implement (spec ()) ~auth:Authentication.public (fun () () ->
         App_effect.return ()))

(* [reformat] parses a request's route inputs and prints them back: the canonical form
   a client would send, without knowing the argument types. *)
let test_reformat _ =
  let spec =
    Spec.Any
      (Spec.get ~security:Authentication.Security.public ~operation_id:"reformat"
         ~response:(Response.no_content ())
         Route.(root / "items" /: item_id /? verbose))
  in
  let reformat path_params query =
    Spec.reformat spec (Http.request ~path_params ~query ())
  in
  (match reformat [ ("id", "007") ] [ ("verbose", "TRUE") ] with
  | Ok target ->
      assert_equal ~printer:Fun.id "/items/7" target.path;
      assert_equal [ ("verbose", "true") ] target.query
  | Error _ -> assert_failure "expected the request to reformat");
  match reformat [ ("id", "x") ] [] with
  | Error (App_error.Invalid_input [ { field = "id"; _ } ]) -> ()
  | _ -> assert_failure "an invalid input is reported as by apply"

type project_id = Project_id of int64

let project_id_codec =
  Scalar_codec.branded_id ~component:"ProjectId"
    ~of_int64:(fun n -> Project_id n)
    ~to_int64:(fun (Project_id n) -> n)

let project_param = Route.param ~name:"project" project_id_codec

module Project_scope = Spec.Scope (struct
  include Spec.Defaults

  type 'a prefix = project_id -> 'a

  let tags = [ "Projects" ]
  let security = Authentication.security scheme.required
  let scope route = Route.scope Route.(root / "api" / "projects" /: project_param) route
end)

let test_spec_scope_and_branded_id _ =
  assert_equal (Ok (Project_id 42L)) (Scalar_codec.parse project_id_codec "42");
  assert_equal "42" (Scalar_codec.print project_id_codec (Project_id 42L));
  (match Scalar_codec.schema project_id_codec with
  | `Assoc fields ->
      assert_equal
        (Some (`String "ProjectId"))
        (List.assoc_opt "x-component-name" fields)
  | _ -> assert_failure "expected branded schema object");
  let spec () : (project_id -> 'r, 'r, string) Spec.wire_no_body =
    Project_scope.get ~operation_id:"getProjectName"
      ~response:(Response.json created_codec)
      Route.(root / "name")
  in
  let contract = Spec.contract (spec ()) in
  assert_equal [ "Projects" ] contract.tags;
  assert_equal "/api/projects/:project/name" contract.path;
  assert_equal (Authentication.security scheme.required) contract.security;
  let public_spec () =
    Project_scope.get ~security:Authentication.Security.public ~tags:[ "Public" ]
      ~operation_id:"getPublicProject" ~response:(Response.no_content ()) Route.root
  in
  let public_contract = Spec.contract (public_spec ()) in
  assert_equal [ "Public" ] public_contract.tags;
  assert_equal Authentication.Security.public public_contract.security;
  assert_equal "/api/projects/:project" public_contract.path

let test_spec_server_adaptation _ =
  let wire_spec () : ('r, 'r, string, string) Spec.wire =
    Spec.post ~operation_id:"echoUpper" ~security:Authentication.Security.public
      ~body:
        (Api_codec.Request.make ~decode:name_of_yojson ~encode:name_to_yojson
           ~validate:Validation.valid ~schema:(`Assoc []))
      ~response:
        (Response.json ~status:`Created
           ~headers:[ Response.header ~name:"X-Echo" ~value:Fun.id () ]
           created_codec)
      Route.(root / "echo")
  in
  let adapted =
    wire_spec ()
    |> Spec.validate_body (fun name ->
        if String.trim name = "" then Validation.invalid "name" "can't be blank"
        else Validation.valid (String.trim name))
    |> Spec.contramap_response String.uppercase_ascii
  in
  assert_equal (Spec.contract (wire_spec ())) (Spec.contract adapted);
  let endpoint =
    Endpoint.implement ~auth:Authentication.public adapted (fun () trimmed ->
        App_effect.return trimmed)
  in
  let ok = handle endpoint (json_request {|{"name":"  ada  "}|}) in
  assert_equal ~printer:string_of_int 201 (status ok);
  assert_equal (`Assoc [ ("name", `String "ADA") ]) (json ok);
  assert_equal (Some "ADA") (List.assoc_opt "X-Echo" ok.headers);
  let bad = handle endpoint (json_request {|{"name":"   "}|}) in
  assert_equal ~printer:string_of_int 422 (status bad);
  assert_equal "invalid_input" (code bad)

let test_form_data_helpers _ =
  let form : Form_data.t =
    {
      fields = [ ("title", "Hello"); ("tag", "a"); ("tag", "b"); ("count", "3") ];
      files =
        [
          {
            name = "attachment";
            filename = "";
            content_type = "application/octet-stream";
            data = "";
          };
          {
            name = "attachment";
            filename = "report.txt";
            content_type = "text/plain";
            data = "body";
          };
        ];
    }
  in
  assert_equal (Some "Hello") (Form_data.field form "title");
  assert_equal [ "a"; "b" ] (Form_data.fields form "tag");
  (match Form_data.file form "attachment" with
  | Some file -> assert_equal "report.txt" file.filename
  | None -> assert_failure "expected non-empty uploaded file");
  assert_equal 1 (List.length (Form_data.files form "attachment"));
  let parsed =
    let open Validation.Syntax in
    let+ title = Form_data.required_field ~name:"title" form
    and+ count = Form_data.parse_field ~name:"count" Scalar_codec.int form
    and+ opt = Form_data.parse_optional_field ~name:"missing" Scalar_codec.int form in
    (title, count, opt)
  in
  assert_equal (Ok ("Hello", 3, None)) parsed;
  let invalid =
    let open Validation.Syntax in
    let+ _a = Form_data.required_field ~name:"missing_field" form
    and+ _b = Form_data.parse_field ~name:"title" Scalar_codec.int form in
    ()
  in
  match invalid with
  | Error errors ->
      assert_equal [ "missing_field"; "title" ]
        (List.map (fun (e : Validation.error) -> e.field) errors)
  | Ok () -> assert_failure "expected accumulated form validation errors"

let test_client_helpers_and_call_response _ =
  let seen = ref [] in
  let transport (request : Api_client.request) =
    seen := request :: !seen;
    let body = Yojson.Safe.to_string (`Assoc [ ("name", `String "ok") ]) in
    Lwt.return
      (Ok
         {
           Api_client.status = 201;
           headers = [ ("Content-Type", "application/json"); ("ETag", "\"v1\"") ];
           body;
         })
  in
  let spec () : ('r, 'r, string, string) Spec.wire =
    Spec.post ~operation_id:"createWidget"
      ~security:(Authentication.security scheme.required)
      ~body:
        (Api_codec.Request.make ~decode:name_of_yojson ~encode:name_to_yojson
           ~validate:Validation.valid ~schema:(`Assoc []))
      ~response:(Response.json ~status:`Created created_codec)
      Route.(root / "widgets")
  in
  let base =
    Orest_web_client.Client.make ~transport ~base_url:"http://example.test/" ()
  in
  let authed =
    base
    |> Orest_web_client.Client.with_token (fun () -> Some "tok-1")
    |> Orest_web_client.Client.with_headers [ ("Idempotency-Key", "k-123") ]
  in
  (match
     Lwt_main.run (Orest_web_client.Client.call_response authed (spec ()) "widget")
   with
  | Ok response ->
      assert_equal 201 response.status;
      assert_equal "ok" response.value;
      assert_equal (Some "\"v1\"") (List.assoc_opt "ETag" response.headers)
  | Error error ->
      assert_failure
        (Format.asprintf "unexpected error: %a" Orest_web_client.Client.pp_error error));
  match !seen with
  | [ request ] ->
      assert_equal (Some "Bearer tok-1")
        (List.assoc_opt "Authorization" request.headers);
      assert_equal (Some "k-123") (List.assoc_opt "Idempotency-Key" request.headers)
  | _ -> assert_failure "expected one recorded request"

let test_check_unique_rejects_parameter_shadowing _ =
  let by_id =
    Spec.Any
      (Spec.get ~operation_id:"getById" ~security:Authentication.Security.public
         ~response:(Response.no_content ())
         Route.(root / "items" /: item_id))
  in
  let by_slug =
    Spec.Any
      (Spec.get ~operation_id:"getBySlug" ~security:Authentication.Security.public
         ~response:(Response.no_content ())
         Route.(root / "items" /: slug))
  in
  let post_slug =
    Spec.Any
      (Spec.post ~operation_id:"postBySlug" ~security:Authentication.Security.public
         ~body:Api_codec.Request.no_body ~response:(Response.no_content ())
         Route.(root / "items" /: slug))
  in
  assert_raises
    (Invalid_argument
       "duplicate route: GET /items/:slug (getBySlug) conflicts with GET /items/:id \
        (getById)") (fun () -> ignore (Spec.contracts [ by_id; by_slug ]));
  ignore (Spec.contracts [ by_id; post_slug ])

let suite =
  "transport-neutral endpoint pipeline"
  >::: [
         "path and query" >:: test_path_and_query;
         "invalid inputs are reported together"
         >:: test_invalid_inputs_are_reported_together;
         "authentication and body" >:: test_authentication_and_body;
         "body limit comes from the request" >:: test_body_limit_comes_from_the_request;
         "exception boundary" >:: test_exception_boundary;
         "query round trip" >:: test_query_round_trip;
         "format and apply agree" >:: test_format_and_apply_agree;
         "security must match" >:: test_security_must_match;
         "reformat" >:: test_reformat;
         "spec scope and branded_id" >:: test_spec_scope_and_branded_id;
         "spec server adaptation" >:: test_spec_server_adaptation;
         "form data helpers" >:: test_form_data_helpers;
         "client helpers and call_response" >:: test_client_helpers_and_call_response;
         "check_unique rejects parameter shadowing"
         >:: test_check_unique_rejects_parameter_shadowing;
       ]

let () = run_test_tt_main suite
