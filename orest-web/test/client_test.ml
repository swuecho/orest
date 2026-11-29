(* The client interpreter against the same specs the server implements, over the
   in-process [Http_harness.transport]: every argument and the body cross the wire through the
   spec's own codecs, and the answer comes back through its response codec. *)

open OUnit2

type item = { slug : string; verbose : bool; owner : string option } [@@deriving yojson]

let schema = `Assoc [ ("type", `String "object") ]

let item_codec =
  Api_codec.Response.make ~encode:item_to_yojson ~decode:item_of_yojson ~schema

let name_body =
  Api_codec.Request.make ~schema
    ~decode:(function
      | `Assoc [ ("name", `String name) ] -> Ok name
      | _ -> Error "expected {\"name\": string}")
    ~encode:(fun name -> `Assoc [ ("name", `String name) ])
    ~validate:(fun name ->
      if String.equal name "" then Validation.invalid "name" "can't be blank"
      else Validation.valid name)

let slug = Route.param ~name:"slug" Scalar_codec.string

let verbose =
  Request_decoder.default false
    (Request_decoder.optional_query ~name:"verbose" Scalar_codec.bool)

let bearer = Authentication.Security.bearer ()

let get_item () =
  Spec.get ~security:Authentication.Security.public ~operation_id:"getItem"
    ~response:(Response.json item_codec)
    Route.(root / "items" /: slug /? verbose)

let create_item () =
  Spec.post ~security:bearer.required ~operation_id:"createItem" ~body:name_body
    ~response:(Response.json ~status:`Created item_codec)
    Route.(root / "items")

let delete_item () =
  Spec.delete ~security:bearer.required ~operation_id:"deleteItem"
    ~response:(Response.no_content ())
    Route.(root / "items" /: slug)

(* A server that answers something its documented codec cannot decode. *)
let broken () =
  Spec.get ~security:Authentication.Security.public ~operation_id:"broken"
    ~response:(Response.json item_codec)
    Route.(root / "broken")

let auth =
  Authentication.bearer (fun token ->
      if String.equal token "secret" then App_effect.return "ada"
      else App_effect.fail App_error.Unauthorized)

let handler =
  Router.router
    (Router.routes
       [
         Endpoint.implement (get_item ()) ~auth:Authentication.public
           (fun slug verbose () -> App_effect.return { slug; verbose; owner = None });
         Endpoint.implement (create_item ()) ~auth:auth.required (fun actor name ->
             App_effect.return
               {
                 slug = name;
                 verbose = false;
                 owner = Some (Authentication.principal actor);
               });
         Endpoint.implement (delete_item ()) ~auth:auth.required (fun _ _ ->
             App_effect.return ());
         Endpoint.implement
           (Spec.get ~security:Authentication.Security.public ~operation_id:"broken"
              ~response:
                (Response.json
                   (Api_codec.Response.contramap
                      (fun () -> `String "not an item")
                      (Api_codec.Response.make ~encode:Fun.id ~decode:Result.ok ~schema)))
              Route.(root / "broken"))
           ~auth:Authentication.public
           (fun () -> App_effect.return ());
       ])

let client ?token () =
  Client.make
    ~token:(fun () -> token)
    ~transport:(Http_harness.transport handler)
    ~base_url:"http://localhost/" ()

let run computation = Lwt_main.run computation

let expect_ok = function
  | Ok value -> value
  | Error error ->
      assert_failure (Format.asprintf "unexpected %a" Client.pp_error error)

let test_path_and_query _ =
  let item = run (Client.call (client ()) (get_item ()) "intro" true) |> expect_ok in
  assert_equal { slug = "intro"; verbose = true; owner = None } item;
  (* A segment that would otherwise end the path or start a query survives. *)
  let item = run (Client.call (client ()) (get_item ()) "a b/c?d" false) |> expect_ok in
  assert_equal "a b/c?d" item.slug

let test_body_and_token _ =
  let item =
    run (Client.call (client ~token:"secret" ()) (create_item ()) "notebook")
    |> expect_ok
  in
  assert_equal { slug = "notebook"; verbose = false; owner = Some "ada" } item;
  run (Client.call (client ~token:"secret" ()) (delete_item ()) "notebook") |> expect_ok

let test_status_errors _ =
  let unauthorized = run (Client.call (client ()) (create_item ()) "notebook") in
  (match unauthorized with
  | Error (Client.Status { status = 401; code = Some "unauthorized"; _ } as err) ->
      assert_equal App_error.Unauthorized
        (Client.to_app_error ~component:"items" ~operation:"create" err)
  | _ -> assert_failure "a missing token is a 401 with the unauthorized code");
  let blank = run (Client.call (client ~token:"secret" ()) (create_item ()) "") in
  Orest_web_testing.Client_assert.validation ~field:"name" "can't be blank" blank;
  match blank with
  | Error
      (Client.Status
         {
           status = 422;
           code = Some "invalid_input";
           details = [ ("name", "can't be blank") ];
           _;
         } as err) ->
      assert_equal
        (App_error.invalid "name" "can't be blank")
        (Client.to_app_error ~component:"items" ~operation:"create" err)
  | _ -> assert_failure "a blank name is a 422 with the invalid_input code and details"

let test_invalid_response _ =
  match run (Client.call (client ()) (broken ())) with
  | Error (Client.Invalid_response _) -> ()
  | _ -> assert_failure "a body the codec rejects is an invalid response"

let test_transport_failure _ =
  let failing =
    Client.make
      ~transport:(fun _ -> Lwt.return (Error "connection refused"))
      ~base_url:"http://localhost" ()
  in
  match run (Client.call failing (get_item ()) "x" false) with
  | Error (Client.Transport "connection refused") -> ()
  | _ -> assert_failure "a transport failure is reported as such"

let test_token_only_where_documented _ =
  let seen = ref [] in
  let recording =
    Client.make
      ~token:(fun () -> Some "secret")
      ~transport:(fun request ->
        seen := request.headers;
        Http_harness.transport handler request)
      ~base_url:"http://localhost" ()
  in
  ignore (run (Client.call recording (get_item ()) "x" false));
  assert_bool "a public operation is sent no token"
    (not (List.mem_assoc "Authorization" !seen));
  ignore (run (Client.call recording (delete_item ()) "x"));
  assert_equal (Some "Bearer secret") (List.assoc_opt "Authorization" !seen)

let () =
  run_test_tt_main
    ("client"
    >::: [
           "path and query" >:: test_path_and_query;
           "body and token" >:: test_body_and_token;
           "status errors" >:: test_status_errors;
           "invalid response" >:: test_invalid_response;
           "transport failure" >:: test_transport_failure;
           "token only where documented" >:: test_token_only_where_documented;
         ])
