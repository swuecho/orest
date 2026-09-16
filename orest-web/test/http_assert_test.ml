open OUnit2

let reply ?(status = 200) ?(headers = []) body : Http_harness.reply =
  { status; headers; body }

let fails fragments f =
  match f () with
  | () -> assert_failure "expected an assertion failure"
  | exception Failure message ->
      List.iter
        (fun fragment ->
          assert_bool
            (Printf.sprintf "missing %S in diagnostic: %s" fragment message)
            (try
               ignore (Str.search_forward (Str.regexp_string fragment) message 0);
               true
             with Not_found -> false))
        fragments

let test_status _ =
  Http_assert.status 201 (reply ~status:201 "created");
  fails [ "expected 201, actual 500"; "Response body:"; "server failed" ] (fun () ->
      Http_assert.status 201 (reply ~status:500 "server failed"))

let test_json _ =
  let expected = Yojson.Safe.from_string {|{"a":1,"b":[{"name":"good"}]}|} in
  Http_assert.json expected (reply {|{"b":[{"name":"good"}],"a":1}|});
  fails [ "$/b/0/name"; "expected \"good\", actual \"bad\"" ] (fun () ->
      Http_assert.json expected (reply {|{"a":1,"b":[{"name":"bad"}]}|}));
  fails [ "$/b"; "<missing>" ] (fun () -> Http_assert.json expected (reply {|{"a":1}|}));
  fails [ "$/extra"; "unexpected field" ] (fun () ->
      Http_assert.json (`Assoc []) (reply {|{"extra":null}|}));
  fails [ "array length 2, actual 1" ] (fun () ->
      Http_assert.json (`List [ `Int 1; `Int 2 ]) (reply "[1]"));
  fails [ "$/a~1b~0c" ] (fun () ->
      Http_assert.json (`Assoc [ ("a/b~c", `Null) ]) (reply "{}"));
  fails [ "Invalid response JSON"; "<html>" ] (fun () ->
      Http_assert.json `Null (reply "<html>"));
  fails [ "expected 1, actual 1.0" ] (fun () -> Http_assert.json (`Int 1) (reply "1.0"))

let test_headers _ =
  let response = reply ~headers:[ ("Set-Cookie", "a=1"); ("set-cookie", "b=2") ] "ok" in
  Http_assert.header ~name:"SET-COOKIE" "b=2" response;
  Http_assert.no_header ~name:"absent" response;
  fails [ "expected \"missing\""; "a=1"; "b=2" ] (fun () ->
      Http_assert.header ~name:"set-cookie" "missing" response);
  fails [ "expected absent" ] (fun () ->
      Http_assert.no_header ~name:"SET-COOKIE" response);
  fails [ "actual []" ] (fun () -> Http_assert.header ~name:"absent" "x" response)

let test_validation _ =
  let details =
    reply
      {|{"details":[{"field":"name","message":"empty"},{"field":"age","message":"invalid"}]}|}
  in
  Http_assert.validation ~field:"name" "empty" details;
  fails [ "field \"name\""; "expected message \"long\""; "empty" ] (fun () ->
      Http_assert.validation ~field:"name" "long" details);
  fails [ "actual []" ] (fun () ->
      Http_assert.validation ~field:"unknown" "empty" details);
  let mapped = reply {|{"errors":{"name":["empty","short"]}}|} in
  Http_assert.validation ~format:Http_assert.Field_map ~field:"name" "short" mapped;
  fails [ "expected a details array" ] (fun () ->
      Http_assert.validation ~field:"name" "empty" mapped);
  fails [ "expected string messages" ] (fun () ->
      Http_assert.validation ~format:Http_assert.Field_map ~field:"name" "empty"
        (reply {|{"errors":{"name":[42]}}|}))

let () =
  run_test_tt_main
    ("http assertions"
    >::: [
           "status" >:: test_status;
           "json" >:: test_json;
           "headers" >:: test_headers;
           "validation" >:: test_validation;
         ])
