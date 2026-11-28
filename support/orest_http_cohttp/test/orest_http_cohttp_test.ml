open OUnit2
open Lwt.Syntax

let with_server ?(reuse_port = false) handler f =
  Lwt_main.run
    (let stop, wake_stop = Lwt.wait () in
     let bound_port, wake_port = Lwt.wait () in
     let server =
       Orest_http_cohttp.serve ~reuse_port ~interface:"127.0.0.1" ~port:0 ~stop
         ~on_listen:(fun p -> Lwt.wakeup_later wake_port p)
         handler
     in
     let* port = bound_port in
     Lwt.finalize
       (fun () -> f port)
       (fun () ->
         Lwt.wakeup_later wake_stop ();
         Lwt.catch (fun () -> server) (fun _ -> Lwt.return_unit)))

let test_get_post_headers_query_and_peer _ =
  let seen_peer = ref None in
  let handler request =
    seen_peer := Orest_web.Http.client request;
    match Orest_web.Http.meth request with
    | `GET ->
        let name = Option.value (Orest_web.Http.query request "name") ~default:"" in
        let custom =
          Option.value (Orest_web.Http.header request "X-Test") ~default:""
        in
        Lwt.return
          (Orest_web.Http.json ~status:`OK
             ~headers:[ ("X-Echo", custom) ]
             (Printf.sprintf {|{"name":"%s"}|} name))
    | `POST ->
        let rec read_all acc =
          let* chunk = (Orest_web.Http.body request).read () in
          match chunk with
          | None -> Lwt.return (String.concat "" (List.rev acc))
          | Some c -> read_all (c :: acc)
        in
        let* body = read_all [] in
        Lwt.return (Orest_web.Http.json ~status:`Created body)
    | _ -> Lwt.return (Orest_web.Http.empty `Method_Not_Allowed)
  in
  with_server handler (fun port ->
      let uri =
        Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/hello?name=world" port)
      in
      let headers = Cohttp.Header.of_list [ ("X-Test", "abc") ] in
      let* resp, body = Cohttp_lwt_unix.Client.get ~headers uri in
      let* body_str = Cohttp_lwt.Body.to_string body in
      assert_equal ~printer:string_of_int 200
        (Cohttp.Code.code_of_status (Cohttp.Response.status resp));
      assert_equal (Some "abc")
        (Cohttp.Header.get (Cohttp.Response.headers resp) "X-Echo");
      assert_equal {|{"name":"world"}|} body_str;
      assert_bool "peer address populated"
        (match !seen_peer with
        | Some p -> String.starts_with ~prefix:"127.0.0.1:" p
        | None -> false);
      let post_uri = Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/items" port) in
      let* resp2, body2 =
        Cohttp_lwt_unix.Client.post
          ~body:(Cohttp_lwt.Body.of_string {|{"ok":true}|})
          post_uri
      in
      let+ body2_str = Cohttp_lwt.Body.to_string body2 in
      assert_equal ~printer:string_of_int 201
        (Cohttp.Code.code_of_status (Cohttp.Response.status resp2));
      assert_equal {|{"ok":true}|} body2_str)

let test_streaming_sse_response _ =
  let handler _request =
    let response =
      Orest_web.Http.stream ~status:`OK ~content_type:"text/event-stream" (fun write ->
          let* () = write "data: one\n\n" in
          let* () = Lwt_unix.sleep 0.01 in
          write "data: two\n\n")
    in
    Lwt.return response
  in
  with_server handler (fun port ->
      let uri = Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/events" port) in
      let* resp, body = Cohttp_lwt_unix.Client.get uri in
      assert_equal ~printer:string_of_int 200
        (Cohttp.Code.code_of_status (Cohttp.Response.status resp));
      assert_equal (Some "text/event-stream")
        (Cohttp.Header.get (Cohttp.Response.headers resp) "Content-Type");
      let+ full = Cohttp_lwt.Body.to_string body in
      assert_equal "data: one\n\ndata: two\n\n" full)

let test_reuse_port_allows_two_listeners _ =
  Lwt_main.run
    (let stop1, wake1 = Lwt.wait () in
     let stop2, wake2 = Lwt.wait () in
     let port_p, wake_port = Lwt.wait () in
     let ok _ = Lwt.return (Orest_web.Http.empty `OK) in
     let s1 =
       Orest_http_cohttp.serve ~reuse_port:true ~interface:"127.0.0.1" ~port:0
         ~stop:stop1
         ~on_listen:(fun p -> Lwt.wakeup_later wake_port p)
         ok
     in
     let* port = port_p in
     let ready2, wake_ready2 = Lwt.wait () in
     let s2 =
       Orest_http_cohttp.serve ~reuse_port:true ~interface:"127.0.0.1" ~port ~stop:stop2
         ~on_listen:(fun p -> Lwt.wakeup_later wake_ready2 p)
         ok
     in
     let* bound2 = ready2 in
     assert_equal ~printer:string_of_int port bound2;
     Lwt.finalize
       (fun () ->
         let uri = Uri.of_string (Printf.sprintf "http://127.0.0.1:%d/" port) in
         let* resp, body = Cohttp_lwt_unix.Client.get uri in
         let+ () = Cohttp_lwt.Body.drain_body body in
         assert_equal ~printer:string_of_int 200
           (Cohttp.Code.code_of_status (Cohttp.Response.status resp)))
       (fun () ->
         Lwt.wakeup_later wake1 ();
         Lwt.wakeup_later wake2 ();
         let* () = Lwt.catch (fun () -> s1) (fun _ -> Lwt.return_unit) in
         Lwt.catch (fun () -> s2) (fun _ -> Lwt.return_unit)))

let suite =
  "orest_http_cohttp"
  >::: [
         "get post headers query and peer" >:: test_get_post_headers_query_and_peer;
         "streaming sse response" >:: test_streaming_sse_response;
         "reuse_port allows two listeners" >:: test_reuse_port_allows_two_listeners;
       ]

let () = run_test_tt_main suite
