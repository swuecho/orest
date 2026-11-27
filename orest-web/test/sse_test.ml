(* Server-Sent Events: the wire format, a stream served through the standard stack,
   keep-alive comments, the documented contract, and a client reading events back. *)

open OUnit2

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (k, v) -> (String.lowercase_ascii k, v)) reply.headers)

let spec ?keep_alive () =
  Spec.get ~operation_id:"watchTicks" ~security:Authentication.Security.public
    ~response:(Response.events ?keep_alive Api_codec.Response.string)
    Route.(root / "ticks")

let serve endpoint =
  Server.handler ~logger:false ~title:"Test API" Server_settings.default
    ~shutdown:(Server_shutdown.create ()) [ endpoint ]

let test_format _ =
  assert_equal ~printer:Fun.id "event: done\nid: 7\nretry: 1000\ndata: a\ndata: b\n\n"
    (Sse.format Fun.id (Sse.event ~name:"done" ~id:"7" ~retry:1000 "a\nb"));
  assert_equal ~printer:Fun.id "data: x\n\n" (Sse.format Fun.id (Sse.event "x"));
  (* A field can't carry a line break (LF or CR): the rest of the line is dropped. *)
  assert_equal ~printer:Fun.id "id: 1\ndata: x\n\n"
    (Sse.format Fun.id (Sse.event ~id:"1\nevil: y" "x"));
  assert_equal ~printer:Fun.id "event: ok\nid: 2\ndata: x\n\n"
    (Sse.format Fun.id (Sse.event ~name:"ok\revil: 1" ~id:"2\r\nevil: 2" "x"))

let test_parse _ =
  let events =
    Sse.parse
      ": keep-alive\n\n\
       event: a\n\
       id: 1\n\
       data: one\n\
       data: two\n\n\
       retry: x\n\n\
       data:three\r\n\n\
       data:four\r\r"
  in
  assert_equal 3 (List.length events);
  let first = List.nth events 0
  and second = List.nth events 1
  and third = List.nth events 2 in
  assert_equal "one\ntwo" first.Sse.data;
  assert_equal (Some "a") first.name;
  assert_equal (Some "1") first.id;
  assert_equal "three" second.data;
  assert_equal None second.name;
  assert_equal "four" third.data;
  (* What [format] writes, [parse] reads back. *)
  let event = Sse.event ~name:"n" ~id:"9" ~retry:5 "multi\nline" in
  assert_equal [ event ] (Sse.parse (Sse.format Fun.id event))

let test_served _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public (spec ()) (fun () () ->
        App_effect.return
          (Sse.of_list [ Sse.event ~id:"1" "hello"; Sse.event ~name:"done" "bye" ]))
  in
  let reply = Http_harness.send (serve endpoint) "/ticks" in
  assert_equal 200 reply.status;
  assert_equal (Some "text/event-stream") (header "Content-Type" reply);
  assert_equal (Some "no-cache") (header "Cache-Control" reply);
  assert_equal ~printer:Fun.id
    "id: 1\ndata: \"hello\"\n\nevent: done\ndata: \"bye\"\n\n" reply.body

let test_keep_alive _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public (spec ~keep_alive:(Some 0.01) ())
      (fun () () ->
        App_effect.return
          (Sse.make (fun send ->
               let open Lwt.Syntax in
               let* () = Lwt_unix.sleep 0.1 in
               send (Sse.event "late"))))
  in
  let reply = Http_harness.send (serve endpoint) "/ticks" in
  assert_bool "a keep-alive comment while the producer was quiet"
    (String.starts_with ~prefix:Sse.keep_alive reply.body);
  assert_equal [ "\"late\"" ]
    (List.map (fun (e : string Sse.event) -> e.data) (Sse.parse reply.body))

let test_contract_and_client _ =
  let contract = Spec.contract (spec ()) in
  (match
     List.find_opt
       (fun (r : Api_contract.response) -> r.status = "200")
       contract.responses
   with
  | Some response ->
      assert_equal [ "text/event-stream" ] response.media_types;
      assert_equal (Some (`Assoc [ ("type", `String "string") ])) response.schema
  | None -> assert_failure "a documented 200");
  match
    Response.Internal.decode
      (Response.events Api_codec.Response.string)
      "id: 1\ndata: \"a\"\n\ndata: \"b\"\n\n"
  with
  | Ok [ first; second ] ->
      assert_equal "a" first.data;
      assert_equal (Some "1") first.id;
      assert_equal "b" second.data
  | Ok _ -> assert_failure "two events"
  | Error message -> assert_failure message

let () =
  run_test_tt_main
    ("sse"
    >::: [
           "format" >:: test_format;
           "parse" >:: test_parse;
           "served" >:: test_served;
           "keep alive" >:: test_keep_alive;
           "contract and client" >:: test_contract_and_client;
         ])
