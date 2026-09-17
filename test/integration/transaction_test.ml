(* Uses only a connection-local temporary table; no application data is modified. *)
open OUnit2
open Orest_infrastructure

let sql_exec sql =
  let open Caqti_request.Infix in
  (Caqti_type.unit -->. Caqti_type.unit) @:- sql

let create =
  Queries.Exec
    ( "scope.create",
      fun (module C : Caqti_lwt.CONNECTION) () ->
        C.exec (sql_exec "CREATE TEMP TABLE orest_scope_probe (value integer)") () )

let insert =
  Queries.Exec
    ( "scope.insert",
      fun (module C : Caqti_lwt.CONNECTION) () ->
        C.exec (sql_exec "INSERT INTO orest_scope_probe VALUES (1)") () )

let count =
  Queries.One
    ( "scope.count",
      fun (module C : Caqti_lwt.CONNECTION) () ->
        let open Caqti_request.Infix in
        C.find
          ((Caqti_type.unit -->! Caqti_type.int)
          @:- "SELECT count(*) FROM orest_scope_probe")
          () )

(* Two independently constructed repositories must see the same uncommitted data. *)
let writer db () = Database.execute db insert ()
let reader db () = Database.execute db count ()

let unwrap = function
  | Ok value -> value
  | Error _ -> assert_failure "database operation failed"

let test_scope _ =
  let url = Sys.getenv "DATABASE_URL" in
  let db = Database.connect_uri url |> unwrap in
  Lwt_main.run
    (Lwt.finalize
       (fun () ->
         let open Lwt.Syntax in
         let* created = Database.execute db create () in
         ignore (unwrap created);
         let escaped = ref None in
         let* result =
           Database.transaction ~operation:"scope.success" db (fun scoped ->
               escaped := Some scoped;
               let write = writer scoped and read = reader scoped in
               let open App_effect.Syntax in
               let* () = write () in
               read ())
         in
         assert_equal (Ok 1) result;
         let* committed = reader db () in
         assert_equal (Ok 1) committed;
         let* failed =
           Database.transaction ~operation:"scope.failure" db (fun scoped ->
               let open App_effect.Syntax in
               let* () = writer scoped () in
               App_effect.fail (App_error.Conflict "cancel write"))
         in
         assert_equal (Error (App_error.Conflict "cancel write")) failed;
         let* after_failure = reader db () in
         assert_equal (Ok 1) after_failure;
         let* nested =
           Database.transaction ~operation:"scope.outer" db (fun scoped ->
               Database.transaction ~operation:"scope.inner" scoped (fun _ ->
                   App_effect.return ()))
         in
         assert_bool "nested transaction rejected" (Result.is_error nested);
         let scoped =
           match !escaped with
           | Some value -> value
           | None -> assert_failure "scope not entered"
         in
         let* closed = reader scoped () in
         assert_bool "escaped handle rejected" (Result.is_error closed);
         let entered, wake_entered = Lwt.wait () in
         let pending, _ = Lwt.task () in
         let cancelled =
           Database.transaction ~operation:"scope.cancel" db (fun scoped ->
               let open App_effect.Syntax in
               let* () = writer scoped () in
               Lwt.wakeup_later wake_entered ();
               pending)
         in
         let* () = entered in
         Lwt.cancel cancelled;
         let* () =
           Lwt.catch
             (fun () ->
               let+ _ = cancelled in
               assert_failure "expected cancellation")
             (function Lwt.Canceled -> Lwt.return_unit | exn -> Lwt.fail exn)
         in
         let+ after_cancel = reader db () in
         assert_equal (Ok 1) after_cancel)
       (fun () -> Database.close db))

let () =
  run_test_tt_main
    ("postgres transaction scope" >::: [ "repository scope" >:: test_scope ])
