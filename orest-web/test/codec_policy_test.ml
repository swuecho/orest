(* Request and response codecs, [Api_codec.Request.and_then], and error policies. *)

open OUnit2

module Text = struct
  let openapi_schema = `Assoc [ ("type", `String "string") ]
  let to_yojson value = `String value
  let of_yojson = function `String value -> Ok value | _ -> Error "expected string"
end

let test_codecs _ =
  let request =
    Api_codec.Request.make ~decode:Text.of_yojson ~encode:Text.to_yojson
      ~schema:Text.openapi_schema ~validate:(fun value ->
        if value = "" then Validation.invalid "name" "is empty"
        else Validation.valid (String.length value))
  in
  assert_equal (Ok "abc") (Api_codec.Request.decode request (Json (`String "abc")));
  assert_equal (Error "expected string") (Api_codec.Request.decode request (Json `Null));
  assert_equal (Ok 3) (Api_codec.Request.validate request "abc");
  assert_bool "validation remains active"
    (Result.is_error (Api_codec.Request.validate request ""));
  assert_equal Text.openapi_schema (Api_codec.Request.schema request);
  let wire =
    Api_codec.Response.make ~encode:Text.to_yojson ~decode:Text.of_yojson
      ~schema:Text.openapi_schema
  in
  let domain = Api_codec.Response.contramap string_of_int wire in
  assert_equal (Api_codec.Response.schema wire) (Api_codec.Response.schema domain);
  let response = Api_codec.Response.(wrap ~key:"values" (list domain)) in
  assert_equal
    (`Assoc [ ("values", `List [ `String "1"; `String "2" ]) ])
    (Api_codec.Response.encode response [ 1; 2 ])

let test_policy _ =
  let schema = Text.openapi_schema in
  let policy =
    Error_policy.make ~schema
      ~request_error_status:(function
        | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
        | error -> Error_policy.status_of_request_error error)
      ~error_body:(fun _ -> `String "application error")
      ~request_error_body:(fun _ -> `String "request error")
      ()
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Test" ~operation_id:"testPolicy" ~policy
         ~body:
           (Api_codec.Request.make ~decode:Text.of_yojson ~encode:Text.to_yojson
              ~schema:Text.openapi_schema ~validate:Validation.valid)
         ~response:
           (Response.json ~description:"Text"
              (Api_codec.Response.make ~encode:Text.to_yojson ~decode:Text.of_yojson
                 ~schema:Text.openapi_schema))
         ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ _ -> App_effect.fail (App_error.Not_found "item"))
  in
  let handler = Dream.router (Dream_adapter.routes [ endpoint ]) in
  let check json status body =
    let reply = Http_harness.send handler ~method_:`POST ~json "/items" in
    assert_equal status reply.status;
    assert_equal (`String body) (Http_harness.json reply)
  in
  check "{" 422 "request error";
  check "\"valid\"" 404 "application error";
  let responses = (Endpoint.contract endpoint).responses in
  assert_bool "no stale 400 response"
    (not (List.exists (fun (r : Api_contract.response) -> r.status = "400") responses));
  List.iter
    (fun status ->
      let response =
        List.find (fun (r : Api_contract.response) -> r.status = status) responses
      in
      assert_equal (Some schema) response.schema)
    [ "422"; "404"; "413"; "415" ]

(* [and_then] adds a check after a codec's own validation and leaves the wire side
   alone. *)
let test_and_then _ =
  let text =
    Api_codec.Request.make ~decode:Text.of_yojson ~encode:Text.to_yojson
      ~schema:Text.openapi_schema ~validate:(fun value ->
        if value = "" then Validation.invalid "name" "is empty"
        else Validation.valid value)
  in
  let calls = ref 0 in
  let length =
    text
    |> Api_codec.Request.and_then (fun value ->
        incr calls;
        if String.length value > 3 then Validation.invalid "name" "is too long"
        else Validation.valid (String.length value))
  in
  assert_equal (Ok 3) (Api_codec.Request.validate length "abc");
  assert_equal
    (Error [ { Validation.field = "name"; message = "is too long" } ])
    (Api_codec.Request.validate length "abcd");
  calls := 0;
  assert_equal
    (Error [ { Validation.field = "name"; message = "is empty" } ])
    (Api_codec.Request.validate length "");
  assert_equal 0 !calls ~msg:"the check runs only after the codec's own validation";
  assert_equal Text.openapi_schema (Api_codec.Request.schema length);
  assert_equal (Ok "abc") (Api_codec.Request.decode length (Json (`String "abc")));
  assert_equal
    (Api_codec.Request.encode text "abc")
    (Api_codec.Request.encode length "abc");
  let rejects codec =
    match Api_codec.Request.and_then Validation.valid codec with
    | _ -> false
    | exception Invalid_argument _ -> true
  in
  assert_bool "an optional body is rejected" (rejects (Api_codec.Request.optional text));
  assert_bool "no_body is rejected" (rejects Api_codec.Request.no_body)

let () =
  run_test_tt_main
    ("codec_policy"
    >::: [
           "codecs" >:: test_codecs;
           "and_then" >:: test_and_then;
           "policy" >:: test_policy;
         ])
