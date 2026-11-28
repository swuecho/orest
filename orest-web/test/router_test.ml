open OUnit2

let ok text _request =
  Lwt.return (Http.bytes ~status:`OK ~content_type:"text/plain" text)

let echo_param name request =
  let value = Option.value (Http.path_param request name) ~default:"<missing>" in
  Lwt.return (Http.bytes ~status:`OK ~content_type:"text/plain" value)

let test_literal_beats_param_and_wildcard _ =
  let handler =
    Router.router
      [
        Router.any "/**" (ok "wildcard");
        Router.get "/users/:id" (echo_param "id");
        Router.get "/users/me" (ok "self");
      ]
  in
  assert_equal "self" (Http_harness.send handler "/users/me").body;
  assert_equal "42" (Http_harness.send handler "/users/42").body;
  assert_equal "a/b" (Http_harness.send handler "/users/a%2Fb").body;
  assert_equal "wildcard" (Http_harness.send handler "/other/path").body

let test_sibling_param_names_backtrack _ =
  let handler =
    Router.router
      [
        Router.get "/items/:id/details" (echo_param "id");
        Router.get "/items/:item_id/history" (echo_param "item_id");
      ]
  in
  assert_equal "10" (Http_harness.send handler "/items/10/details").body;
  assert_equal "20" (Http_harness.send handler "/items/20/history").body;
  assert_equal 404 (Http_harness.send handler "/items/30/unknown").status

let test_head_fallback_and_405_allow _ =
  let method_not_allowed names _request =
    Lwt.return
      (Http.empty ~headers:[ ("Allow", String.concat ", " names) ] `Method_Not_Allowed)
  in
  let handler =
    Router.router ~method_not_allowed ~head_falls_back_to_get:true
      [
        Router.options "/**" (fun _ -> Lwt.return (Http.empty `No_Content));
        Router.get "/items/:id" (echo_param "id");
        Router.delete "/items/:id" (ok "deleted");
        Router.post "/only-post" (ok "posted");
      ]
  in
  assert_equal 200 (Http_harness.send handler ~method_:`HEAD "/items/7").status;
  assert_equal 204 (Http_harness.send handler ~method_:`OPTIONS "/items/7").status;
  let wrong = Http_harness.send handler ~method_:`POST "/items/7" in
  assert_equal 405 wrong.status;
  assert_equal (Some "GET, HEAD, DELETE") (List.assoc_opt "Allow" wrong.headers);
  let head_on_post = Http_harness.send handler ~method_:`HEAD "/only-post" in
  assert_equal 405 head_on_post.status;
  assert_equal (Some "POST") (List.assoc_opt "Allow" head_on_post.headers);
  assert_equal 404 (Http_harness.send handler "/does-not-exist").status

let with_temp_dir f =
  let dir = Filename.temp_file "orest_static_" "" in
  Sys.remove dir;
  Unix.mkdir dir 0o755;
  let rec rm path =
    if Sys.is_directory path then (
      Array.iter (fun entry -> rm (Filename.concat path entry)) (Sys.readdir path);
      Unix.rmdir path)
    else Sys.remove path
  in
  Fun.protect ~finally:(fun () -> if Sys.file_exists dir then rm dir) (fun () -> f dir)

let write_file path content =
  Out_channel.with_open_bin path (fun oc -> output_string oc content)

let test_static_files_etag_traversal_and_spa _ =
  with_temp_dir (fun root ->
      write_file (Filename.concat root "index.html") "<h1>Home</h1>";
      write_file (Filename.concat root "app.js") "console.log(1);";
      let handler =
        Router.router [ Router.static ~spa_fallback:"index.html" ~root "/assets" ]
      in
      let js = Http_harness.send handler "/assets/app.js" in
      assert_equal 200 js.status;
      assert_equal "console.log(1);" js.body;
      assert_equal (Some "text/javascript; charset=utf-8")
        (List.assoc_opt "Content-Type" js.headers);
      let etag =
        match List.assoc_opt "ETag" js.headers with
        | Some tag -> tag
        | None -> assert_failure "expected ETag header"
      in
      let cached =
        Http_harness.send handler ~headers:[ ("If-None-Match", etag) ] "/assets/app.js"
      in
      assert_equal 304 cached.status;
      assert_equal "" cached.body;
      (* Directory request serves index.html. *)
      let index = Http_harness.send handler "/assets" in
      assert_equal 200 index.status;
      assert_equal "<h1>Home</h1>" index.body;
      (* Unknown route under /assets falls back to SPA index.html. *)
      let spa = Http_harness.send handler "/assets/dashboard/settings" in
      assert_equal 200 spa.status;
      assert_equal "<h1>Home</h1>" spa.body;
      (* Path traversal is rejected (without SPA fallback). *)
      let strict = Router.router [ Router.static ~root "/assets" ] in
      assert_equal 404 (Http_harness.send strict "/assets/%2e%2e/etc/passwd").status;
      assert_equal 404 (Http_harness.send strict "/assets/missing.css").status)

let suite =
  "router"
  >::: [
         "literal beats param and wildcard" >:: test_literal_beats_param_and_wildcard;
         "sibling param names backtrack" >:: test_sibling_param_names_backtrack;
         "head fallback and 405 allow" >:: test_head_fallback_and_405_allow;
         "static files etag traversal and spa"
         >:: test_static_files_etag_traversal_and_spa;
       ]

let () = run_test_tt_main suite
