(* The PostgreSQL idempotency store, on a database of its own: the store's outcomes,
   expiry, and two server instances sharing it, so a retry that reaches the other
   instance is still replayed. *)

open OUnit2
open Orest_web
open Orest_web_runtime
open Orest_web_testing

let server =
  Option.value
    (Sys.getenv_opt "DATABASE_URL")
    ~default:"postgresql://orest:orest@localhost:5439/orest"

let exec url sql =
  let open Caqti_request.Infix in
  let request = (Caqti_type.unit ->. Caqti_type.unit) ~oneshot:true sql in
  match
    Caqti_lwt_unix.with_connection (Uri.of_string url) (fun (module C) ->
        C.exec request ())
    |> Lwt_main.run
  with
  | Ok () -> ()
  | Error error -> assert_failure (Caqti_error.show error)

let database =
  lazy
    (let name = Printf.sprintf "orest_qb_test_%d" (Unix.getpid ()) in
     let url = Uri.with_path (Uri.of_string server) ("/" ^ name) |> Uri.to_string in
     exec server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name);
     exec server (Printf.sprintf "CREATE DATABASE %s" name);
     exec url Orest_qb.Idempotency_store.create_table_sql;
     match Orest_qb.Database.connect_uri url with
     | Error _ -> assert_failure "connect"
     | Ok database ->
         at_exit (fun () ->
             Lwt_main.run (Orest_qb.Database.close database);
             exec server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name));
         database)

let test_outcomes _ =
  let store = Orest_qb.Idempotency_store.create (Lazy.force database) in
  let start key fingerprint = Lwt_main.run (store.start ~key ~fingerprint) in
  assert_equal Idempotency.Started (start "a" "f1");
  assert_equal Idempotency.In_progress (start "a" "f1");
  assert_equal Idempotency.Mismatch (start "a" "f2");
  let answer =
    { Idempotency.status = 201; headers = [ ("X-A", "1"); ("X-A", "2") ]; body = "ok" }
  in
  Lwt_main.run (store.finish ~key:"a" answer);
  assert_equal (Idempotency.Replay answer) (start "a" "f1");
  Lwt_main.run (store.abandon ~key:"a");
  assert_equal Idempotency.Started (start "a" "f2");
  let expired = Orest_qb.Idempotency_store.create ~ttl:(-1.) (Lazy.force database) in
  assert_equal Idempotency.Started
    (Lwt_main.run (expired.start ~key:"b" ~fingerprint:"f1"));
  assert_equal Idempotency.Started
    (Lwt_main.run (expired.start ~key:"b" ~fingerprint:"f2"))

let test_two_instances _ =
  let counter = ref 0 in
  let body =
    Api_codec.Request.make
      ~schema:(`Assoc [ ("type", `String "string") ])
      ~decode:(function `String s -> Ok s | _ -> Error "expected a string")
      ~encode:(fun s -> `String s)
      ~validate:(fun s -> Ok s)
  in
  let instance () =
    Server.handler ~logger:false
      ~idempotency:(Orest_qb.Idempotency_store.create (Lazy.force database))
      ~title:"Test API" Server_settings.default ~shutdown:(Server_shutdown.create ())
      [
        Endpoint.implement ~auth:Authentication.public
          (Spec.post ~idempotent:true ~operation_id:"pay"
             ~security:Authentication.Security.public ~body
             ~response:(Response.json ~status:`Created Api_codec.Response.string)
             Route.(root / "payments"))
          (fun () text ->
            incr counter;
            App_effect.return (Printf.sprintf "%s #%d" text !counter));
      ]
  in
  let first, second = (instance (), instance ()) in
  let pay handler =
    Http_harness.send handler ~method_:`POST
      ~headers:[ (Idempotency.header, "order-77") ]
      ~json:{|"10 EUR"|} "/payments"
  in
  let a = pay first in
  let b = pay second in
  assert_equal 201 b.status;
  assert_equal (Http_harness.json a) (Http_harness.json b);
  assert_equal 1 !counter

let () =
  run_test_tt_main
    ("idempotency store"
    >::: [ "outcomes" >:: test_outcomes; "two instances" >:: test_two_instances ])
