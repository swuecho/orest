(* The endpoint pipeline over literal [Http] requests: path, query, authentication,
   body, errors, and the exception boundary, with no server in the build. *)

open OUnit2

let item_id = Route.param ~name:"id" Scalar_codec.int64

let item_codec =
  Api_codec.Response.make
    ~encode:(fun (id, verbose) ->
      `Assoc [ ("id", `Int (Int64.to_int id)); ("verbose", `Bool verbose) ])
    ~schema:(`Assoc [ ("type", `String "object") ])

let get_item =
  Endpoint.get ~auth:Authentication.public ~operation_id:"getItem"
    ~request:
      (Request_decoder.default false
         (Request_decoder.optional_query ~name:"verbose" Scalar_codec.bool))
    ~response:(Response.json item_codec)
    Route.(root / "items" /: item_id)
    (fun id () verbose -> App_effect.return (id, Lazy.force verbose))

let name_of_yojson = function
  | `Assoc [ ("name", `String name) ] -> Ok name
  | _ -> Error "expected {\"name\": string}"

let created_codec =
  Api_codec.Response.make
    ~encode:(fun name -> `Assoc [ ("name", `String name) ])
    ~schema:(`Assoc [ ("type", `String "object") ])

let scheme =
  Authentication.bearer (fun token ->
      if String.equal token "secret" then App_effect.return "alice"
      else App_effect.fail App_error.Unauthorized)

let create_item =
  Endpoint.post ~auth:scheme.required ~operation_id:"createItem"
    ~body:
      (Api_codec.Request.make ~decode:name_of_yojson
         ~validate:(fun name ->
           if String.equal name "" then Validation.invalid "name" "can't be blank"
           else Validation.valid name)
         ~schema:(`Assoc []))
    ~response:(Response.json ~status:`Created created_codec)
    Route.(root / "items")
    (fun _actor name _ -> App_effect.return name)

let failing =
  Endpoint.get ~auth:Authentication.public ~operation_id:"failing"
    ~response:(Response.json created_codec)
    Route.(root / "failing")
    (fun () _ -> raise Not_found)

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

let suite =
  "transport-neutral endpoint pipeline"
  >::: [
         "path and query" >:: test_path_and_query;
         "invalid inputs are reported together"
         >:: test_invalid_inputs_are_reported_together;
         "authentication and body" >:: test_authentication_and_body;
         "body limit comes from the request" >:: test_body_limit_comes_from_the_request;
         "exception boundary" >:: test_exception_boundary;
       ]

let () = run_test_tt_main suite
