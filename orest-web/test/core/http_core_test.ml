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
       ]

let () = run_test_tt_main suite
