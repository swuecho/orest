(* Idempotency keys: a retry replays the first answer, a reused key is refused, keys are
   per credential and per operation, a server error frees the key, and the contract
   documents the header. *)

open OUnit2

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (k, v) -> (String.lowercase_ascii k, v)) reply.headers)

let text_body =
  Api_codec.Request.make
    ~schema:(`Assoc [ ("type", `String "string") ])
    ~decode:(function `String s -> Ok s | _ -> Error "expected a string")
    ~encode:(fun s -> `String s)
    ~validate:(fun s -> Ok s)

(* Each call that runs takes the next number, so a replay is visible as a repeat. *)
let served () =
  let counter = ref 0 in
  let create =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~idempotent:true ~operation_id:"createOrder"
         ~security:Authentication.Security.public ~body:text_body
         ~response:(Response.json ~status:`Created Api_codec.Response.string)
         Route.(root / "orders"))
      (fun () text ->
        if text = "boom" then failwith "server failure";
        incr counter;
        App_effect.return (Printf.sprintf "%s #%d" text !counter))
  in
  let plain =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~operation_id:"createNote" ~security:Authentication.Security.public
         ~body:text_body
         ~response:(Response.json Api_codec.Response.string)
         Route.(root / "notes"))
      (fun () text ->
        incr counter;
        App_effect.return (Printf.sprintf "%s #%d" text !counter))
  in
  Server.handler ~logger:false ~title:"Test API" Server_settings.default
    ~shutdown:(Server_shutdown.create ()) [ create; plain ]

let post ?(headers = []) ?key handler target json =
  let headers =
    match key with Some key -> (Idempotency.header, key) :: headers | None -> headers
  in
  Http_harness.send handler ~method_:`POST ~headers ~json target

let test_replay _ =
  let handler = served () in
  let first = post handler ~key:"k1" "/orders" {|"tea"|} in
  assert_equal 201 first.status;
  assert_equal (`String "tea #1") (Http_harness.json first);
  assert_equal None (header "Idempotent-Replayed" first);
  let retry = post handler ~key:"k1" "/orders" {|"tea"|} in
  assert_equal 201 retry.status;
  assert_equal (`String "tea #1") (Http_harness.json retry);
  assert_equal (Some "true") (header "Idempotent-Replayed" retry);
  (* Without a key, every request runs. *)
  let a = post handler "/orders" {|"tea"|} and b = post handler "/orders" {|"tea"|} in
  assert_bool "both ran" (Http_harness.json a <> Http_harness.json b)

let test_refusals _ =
  let handler = served () in
  ignore (post handler ~key:"k2" "/orders" {|"tea"|});
  let other = post handler ~key:"k2" "/orders" {|"coffee"|} in
  assert_equal 422 other.status;
  Http_assert.validation ~field:Idempotency.header
    "was already used for a different request" other;
  let long = post handler ~key:(String.make 256 'x') "/orders" {|"tea"|} in
  assert_equal 422 long.status;
  let empty = post handler ~key:"" "/orders" {|"tea"|} in
  assert_equal 422 empty.status

let test_scope _ =
  let handler = served () in
  let mine = post handler ~key:"k3" "/orders" {|"tea"|} in
  let theirs =
    post handler ~key:"k3"
      ~headers:[ ("Authorization", "Bearer other") ]
      "/orders" {|"tea"|}
  in
  assert_bool "another credential's key is its own"
    (Http_harness.json mine <> Http_harness.json theirs);
  (* An operation that did not opt in ignores the header. *)
  let n1 = post handler ~key:"k4" "/notes" {|"x"|} in
  let n2 = post handler ~key:"k4" "/notes" {|"x"|} in
  assert_bool "not idempotent" (Http_harness.json n1 <> Http_harness.json n2)

let test_server_error_frees_key _ =
  let handler = served () in
  let failed = post handler ~key:"k5" "/orders" {|"boom"|} in
  assert_equal 500 failed.status;
  let again = post handler ~key:"k5" "/orders" {|"boom"|} in
  assert_equal 500 again.status;
  assert_equal None (header "Idempotent-Replayed" again)

let test_store _ =
  let store = Idempotency.memory () in
  let start fingerprint = Lwt_main.run (store.start ~key:"k" ~fingerprint) in
  assert_equal Idempotency.Started (start "a");
  assert_equal Idempotency.In_progress (start "a");
  assert_equal Idempotency.Mismatch (start "b");
  let answer = { Idempotency.status = 200; headers = []; body = "ok" } in
  Lwt_main.run (store.finish ~key:"k" answer);
  assert_equal (Idempotency.Replay answer) (start "a");
  Lwt_main.run (store.abandon ~key:"k");
  assert_equal Idempotency.Started (start "b");
  let expired = Idempotency.memory ~ttl:(-1.) () in
  ignore (Lwt_main.run (expired.start ~key:"k" ~fingerprint:"a"));
  assert_equal Idempotency.Started
    (Lwt_main.run (expired.start ~key:"k" ~fingerprint:"b"))

let test_contract _ =
  let contract =
    Spec.contract
      (Spec.post ~idempotent:true ~operation_id:"createOrder"
         ~security:Authentication.Security.public ~body:text_body
         ~response:(Response.json Api_codec.Response.string)
         Route.(root / "orders"))
  in
  match contract.parameters with
  | [ parameter ] ->
      assert_equal Idempotency.header parameter.name;
      assert_equal `Header parameter.location;
      assert_bool "optional" (not parameter.required)
  | _ -> assert_failure "one documented header"

let test_auth_runs_before_idempotency _ =
  let counter = ref 0 in
  let started = ref 0 in
  let inner = Idempotency.memory () in
  let store : Idempotency.store =
    {
      start =
        (fun ~key ~fingerprint ->
          incr started;
          inner.start ~key ~fingerprint);
      finish = inner.finish;
      abandon = inner.abandon;
    }
  in
  let bearer =
    Authentication.bearer (fun token ->
        if String.equal token "good" then App_effect.return "alice"
        else App_effect.fail App_error.Unauthorized)
  in
  let endpoint =
    Endpoint.implement ~auth:bearer.required
      (Spec.post ~idempotent:true ~operation_id:"createProtectedOrder"
         ~security:(Authentication.security bearer.required)
         ~body:text_body
         ~response:(Response.json ~status:`Created Api_codec.Response.string)
         Route.(root / "orders"))
      (fun _principal text ->
        incr counter;
        App_effect.return (Printf.sprintf "%s #%d" text !counter))
  in
  let served =
    Server.handler ~logger:false ~idempotency:store ~title:"Test API"
      Server_settings.default ~shutdown:(Server_shutdown.create ()) [ endpoint ]
  in
  (* Unauthenticated requests fail 401 before touching the idempotency store. *)
  let unauth = post served ~key:"k-auth" "/orders" {|"tea"|} in
  assert_equal 401 unauth.status;
  assert_equal 0 !started;
  let bad_token =
    post served ~key:"k-auth"
      ~headers:[ ("Authorization", "Bearer bad") ]
      "/orders" {|"tea"|}
  in
  assert_equal 401 bad_token.status;
  assert_equal 0 !started;
  let ok =
    post served ~key:"k-auth"
      ~headers:[ ("Authorization", "Bearer good") ]
      "/orders" {|"tea"|}
  in
  assert_equal 201 ok.status;
  assert_equal 1 !started;
  assert_equal 1 !counter

let test_memory_max_entries _ =
  assert_raises (Invalid_argument "Idempotency.memory: max_entries must be at least 1")
    (fun () -> ignore (Idempotency.memory ~max_entries:0 ()));
  let store = Idempotency.memory ~max_entries:2 () in
  let ans label = { Idempotency.status = 200; headers = []; body = label } in
  assert_equal Idempotency.Started
    (Lwt_main.run (store.start ~key:"k1" ~fingerprint:"a"));
  Lwt_main.run (store.finish ~key:"k1" (ans "1"));
  assert_equal Idempotency.Started
    (Lwt_main.run (store.start ~key:"k2" ~fingerprint:"a"));
  Lwt_main.run (store.finish ~key:"k2" (ans "2"));
  (* Inserting a third key evicts the oldest (k1) while keeping k2. *)
  assert_equal Idempotency.Started
    (Lwt_main.run (store.start ~key:"k3" ~fingerprint:"a"));
  Lwt_main.run (store.finish ~key:"k3" (ans "3"));
  assert_equal
    (Idempotency.Replay (ans "2"))
    (Lwt_main.run (store.start ~key:"k2" ~fingerprint:"a"));
  assert_equal Idempotency.Started
    (Lwt_main.run (store.start ~key:"k1" ~fingerprint:"a"))

let test_content_length_fast_reject _ =
  let read_called = ref false in
  let body : Http.body =
    {
      read =
        (fun () ->
          read_called := true;
          Lwt.return (Some {|"tea"|}));
      close = (fun () -> Lwt.return_unit);
    }
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~idempotent:true ~max_body_bytes:10 ~operation_id:"createOrder"
         ~security:Authentication.Security.public ~body:text_body
         ~response:(Response.json ~status:`Created Api_codec.Response.string)
         Route.(root / "orders"))
      (fun () text -> App_effect.return text)
  in
  let request =
    Http.request ~meth:`POST ~target:"/orders"
      ~headers:
        [
          ("Content-Type", "application/json");
          ("Content-Length", "100");
          (Idempotency.header, "k-big");
        ]
      ~idempotency:(Idempotency.memory ()) ~body ()
  in
  let response = Lwt_main.run (Endpoint.handle endpoint request) in
  assert_equal 413 (Http.status_to_int response.status);
  assert_bool "body stream was not read when Content-Length exceeded limit"
    (not !read_called)

let test_multiple_cookie_headers_scoped _ =
  let counter = ref 0 in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~idempotent:true ~operation_id:"createOrder"
         ~security:Authentication.Security.public ~body:text_body
         ~response:(Response.json ~status:`Created Api_codec.Response.string)
         Route.(root / "orders"))
      (fun () text ->
        incr counter;
        App_effect.return (Printf.sprintf "%s #%d" text !counter))
  in
  let store = Idempotency.memory () in
  let run cookies =
    let headers =
      ("Content-Type", "application/json")
      :: (Idempotency.header, "k-cookie")
      :: List.map (fun value -> ("Cookie", value)) cookies
    in
    Lwt_main.run
      (Endpoint.handle endpoint
         (Http.request ~meth:`POST ~target:"/orders" ~headers ~idempotency:store
            ~body:(Http.string_body {|"tea"|}) ()))
  in
  let first = run [ "theme=dark"; "session=alice" ] in
  let second = run [ "theme=dark"; "session=bob" ] in
  assert_bool "distinct second Cookie headers do not share a key"
    (first.body <> second.body)

let test_abandon_runs_with_fresh_deadline _ =
  let abandon_budget = ref None in
  let inner = Idempotency.memory () in
  let store : Idempotency.store =
    {
      start = inner.start;
      finish = inner.finish;
      abandon =
        (fun ~key ->
          abandon_budget := App_effect.remaining ();
          inner.abandon ~key);
    }
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~idempotent:true ~operation_id:"createOrder"
         ~security:Authentication.Security.public ~body:text_body
         ~response:(Response.json ~status:`Created Api_codec.Response.string)
         Route.(root / "orders"))
      (fun () _text -> Lwt.fail Lwt.Canceled)
  in
  let request =
    Http.request ~meth:`POST ~target:"/orders"
      ~headers:
        [ ("Content-Type", "application/json"); (Idempotency.header, "k-cancel") ]
      ~idempotency:store ~body:(Http.string_body {|"tea"|}) ()
  in
  assert_raises Lwt.Canceled (fun () ->
      Lwt_main.run
        (App_effect.run_with_deadline
           (Unix.gettimeofday () -. 10.0)
           (fun () -> Endpoint.handle endpoint request)));
  match !abandon_budget with
  | Some remaining ->
      assert_bool "abandon saw a fresh positive cleanup deadline" (remaining > 0.0)
  | None -> assert_failure "expected abandon to run with a cleanup deadline"

let () =
  run_test_tt_main
    ("idempotency"
    >::: [
           "replay" >:: test_replay;
           "refusals" >:: test_refusals;
           "scope" >:: test_scope;
           "server error frees the key" >:: test_server_error_frees_key;
           "store" >:: test_store;
           "contract" >:: test_contract;
           "auth runs before idempotency" >:: test_auth_runs_before_idempotency;
           "memory max_entries" >:: test_memory_max_entries;
           "content-length fast reject" >:: test_content_length_fast_reject;
           "multiple cookie headers scoped" >:: test_multiple_cookie_headers_scoped;
           "abandon runs with fresh deadline" >:: test_abandon_runs_with_fresh_deadline;
         ])
