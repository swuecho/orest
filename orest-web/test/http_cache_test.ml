(* Conditional GET and gzip compression, through the standard stack: tags, 304s, which
   responses are compressed, the -gzip validator, and a stream left untouched. *)

open OUnit2

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (k, v) -> (String.lowercase_ascii k, v)) reply.headers)

let big = String.concat "," (List.init 400 (fun i -> Printf.sprintf "\"item %d\"" i))
let small = "\"tiny\""

let text_endpoint ~operation_id path body =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id ~security:Authentication.Security.public
       ~response:(Response.json Api_codec.Response.string)
       Route.(root / path))
    (fun () () -> App_effect.return body)

let events =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"watch" ~security:Authentication.Security.public
       ~response:(Response.events ~keep_alive:None Api_codec.Response.string)
       Route.(root / "watch"))
    (fun () () ->
      App_effect.return (Sse.of_list (List.init 50 (fun _ -> Sse.event big))))

let handler ?etag ?compression () =
  Server.handler ~logger:false ?etag ?compression ~title:"Test API"
    Server_settings.default ~shutdown:(Server_shutdown.create ())
    [
      text_endpoint ~operation_id:"big" "big" big;
      text_endpoint ~operation_id:"small" "small" small;
      events;
    ]

let gunzip input =
  let i = De.bigstring_create De.io_buffer_size in
  let o = De.bigstring_create De.io_buffer_size in
  let output = Buffer.create (String.length input * 4) in
  let position = ref 0 in
  let refill buffer =
    let length = min (String.length input - !position) De.io_buffer_size in
    for k = 0 to length - 1 do
      Bigarray.Array1.unsafe_set buffer k input.[!position + k]
    done;
    position := !position + length;
    length
  in
  let flush buffer length =
    for k = 0 to length - 1 do
      Buffer.add_char output (Bigarray.Array1.unsafe_get buffer k)
    done
  in
  match Gz.Higher.uncompress ~refill ~flush i o with
  | Ok _ -> Buffer.contents output
  | Error (`Msg message) -> assert_failure message

let test_etag _ =
  let served = handler () in
  let first = Http_harness.send served "/small" in
  assert_equal 200 first.status;
  let tag = Option.get (header "ETag" first) in
  assert_equal ~printer:Fun.id (Conditional_get.etag_of_body first.body) tag;
  let again = Http_harness.send served ~headers:[ ("If-None-Match", tag) ] "/small" in
  assert_equal 304 again.status;
  assert_equal "" again.body;
  assert_equal (Some tag) (header "ETag" again);
  let weak =
    Http_harness.send served ~headers:[ ("If-None-Match", "\"x\", W/" ^ tag) ] "/small"
  in
  assert_equal 304 weak.status;
  let other =
    Http_harness.send served ~headers:[ ("If-None-Match", "\"x\"") ] "/small"
  in
  assert_equal 200 other.status;
  (* Only GET and HEAD are conditional here, and only a 200 is tagged. *)
  let missing = Http_harness.send served "/nowhere" in
  assert_equal None (header "ETag" missing);
  let off = Http_harness.send (handler ~etag:false ()) "/small" in
  assert_equal None (header "ETag" off)

let test_matches _ =
  assert_bool "star" (Conditional_get.matches ~if_none_match:"*" "\"a\"");
  assert_bool "gzip variant"
    (Conditional_get.matches ~if_none_match:"\"a-gzip\"" "\"a\"");
  assert_bool "list" (Conditional_get.matches ~if_none_match:"\"b\", \"a\"" "\"a\"");
  assert_bool "different" (not (Conditional_get.matches ~if_none_match:"\"b\"" "\"a\""))

let test_accepts _ =
  assert_bool "gzip" (Compression.accepts_gzip "gzip, deflate, br");
  assert_bool "star" (Compression.accepts_gzip "br;q=1.0, *;q=0.5");
  assert_bool "refused" (not (Compression.accepts_gzip "gzip;q=0, br"));
  assert_bool "uppercase Q refused" (not (Compression.accepts_gzip "gzip;Q=0, br"));
  assert_bool "uppercase Q accepted" (Compression.accepts_gzip "gzip;Q=0.5");
  assert_bool "absent" (not (Compression.accepts_gzip "br, identity"))

let test_compression _ =
  let served = handler () in
  let gzip = [ ("Accept-Encoding", "gzip, br") ] in
  let reply = Http_harness.send served ~headers:gzip "/big" in
  assert_equal 200 reply.status;
  assert_equal (Some "gzip") (header "Content-Encoding" reply);
  assert_equal (Some "Accept-Encoding") (header "Vary" reply);
  assert_bool "smaller" (String.length reply.body < String.length big);
  assert_equal ~printer:Fun.id (Yojson.Safe.to_string (`String big)) (gunzip reply.body);
  (* The compressed representation has its own validator, which still revalidates, and
     304 keeps Vary: Accept-Encoding so caches stay keyed by encoding. *)
  let tag = Option.get (header "ETag" reply) in
  assert_bool "tag marked" (String.ends_with ~suffix:"-gzip\"" tag);
  let again =
    Http_harness.send served ~headers:(("If-None-Match", tag) :: gzip) "/big"
  in
  assert_equal 304 again.status;
  assert_equal (Some "Accept-Encoding") (header "Vary" again);
  (* HEAD does not compress its empty body, while keeping Vary: Accept-Encoding. *)
  let head = Http_harness.send served ~method_:`HEAD ~headers:gzip "/big" in
  assert_equal 200 head.status;
  assert_equal "" head.body;
  assert_equal None (header "Content-Encoding" head);
  assert_equal (Some "Accept-Encoding") (header "Vary" head);
  (* Without Accept-Encoding, small bodies, or compression off: sent as they are. *)
  let plain = Http_harness.send served "/big" in
  assert_equal None (header "Content-Encoding" plain);
  assert_equal (Some "Accept-Encoding") (header "Vary" plain);
  let tiny = Http_harness.send served ~headers:gzip "/small" in
  assert_equal None (header "Content-Encoding" tiny);
  let off = Http_harness.send (handler ~compression:false ()) ~headers:gzip "/big" in
  assert_equal None (header "Content-Encoding" off)

let test_stream_untouched _ =
  let reply =
    Http_harness.send (handler ()) ~headers:[ ("Accept-Encoding", "gzip") ] "/watch"
  in
  assert_equal None (header "Content-Encoding" reply);
  assert_equal None (header "ETag" reply);
  assert_equal 50 (List.length (Sse.parse reply.body))

let () =
  run_test_tt_main
    ("http cache"
    >::: [
           "etag" >:: test_etag;
           "matches" >:: test_matches;
           "accepts gzip" >:: test_accepts;
           "compression" >:: test_compression;
           "stream untouched" >:: test_stream_untouched;
         ])
