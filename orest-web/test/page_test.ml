(* Cursor pagination: cursors round-trip, the query inputs, of_rows, and a paged
   endpoint walked from the first page to the last. *)

open OUnit2

let items = List.init 45 (fun i -> i + 1)

let endpoint =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"listNumbers" ~security:Authentication.Security.public
       ~response:
         (Response.json
            (Page.response
               (Api_codec.Response.contramap string_of_int Api_codec.Response.string)))
       Route.(
         root / "numbers" /? Page.query ~default_limit:10 ~max_limit:20 Page.int_cursor))
    (fun (page : int Page.request) () () ->
      (* What a keyset query does: rows after the key, in key order, limit + 1. *)
      let after = Option.value page.after ~default:0 in
      let rows = List.filter (fun n -> n > after) items in
      let rows = List.filteri (fun i _ -> i < page.limit + 1) rows in
      App_effect.return
        (Page.of_rows Page.int_cursor ~limit:page.limit ~key:Fun.id rows))

let handler =
  Server.handler ~logger:false ~title:"Test API" Server_settings.default
    ~shutdown:(Server_shutdown.create ()) [ endpoint ]

let page target =
  let reply = Http_harness.send handler target in
  assert_equal ~printer:string_of_int 200 reply.status;
  match Http_harness.json reply with
  | `Assoc fields ->
      let items =
        match List.assoc "items" fields with
        | `List values ->
            List.map (function `String s -> int_of_string s | _ -> -1) values
        | _ -> []
      in
      let next =
        match List.assoc "next_cursor" fields with `String c -> Some c | _ -> None
      in
      (items, next)
  | _ -> assert_failure "expected an object"

let test_walk _ =
  let rec walk target acc pages =
    let items, next = page target in
    match next with
    | Some cursor ->
        walk ("/numbers?limit=20&cursor=" ^ cursor) (acc @ items) (pages + 1)
    | None -> (acc @ items, pages + 1)
  in
  let seen, pages = walk "/numbers?limit=20" [] 0 in
  assert_equal items seen;
  assert_equal 3 pages;
  (* An exact multiple: the last full page says there is no next one. *)
  let first, next = page "/numbers?limit=15" in
  assert_equal 15 (List.length first);
  assert_bool "a next page" (Option.is_some next);
  let _, last_next =
    page ("/numbers?limit=15&cursor=" ^ Page.token Page.int_cursor 30)
  in
  assert_equal None last_next

let test_inputs _ =
  let default, _ = page "/numbers" in
  assert_equal 10 (List.length default);
  let status target = (Http_harness.send handler target).status in
  assert_equal 422 (status "/numbers?limit=0");
  assert_equal 422 (status "/numbers?limit=21");
  assert_equal 422 (status "/numbers?limit=ten");
  let forged = Http_harness.send handler "/numbers?cursor=not-a-cursor!" in
  assert_equal 422 forged.status;
  Http_assert.validation ~field:"cursor" "is not a valid cursor" forged;
  (* A token of another kind of key is no cursor of this one either. *)
  assert_equal 422 (status ("/numbers?cursor=" ^ Page.token Page.string_cursor "x"));
  let documented =
    List.map
      (fun (p : Api_contract.parameter) -> p.name)
      (Endpoint.contract endpoint).parameters
  in
  assert_equal [ "cursor"; "limit" ] documented

let test_cursor _ =
  let pair =
    Page.cursor
      ~encode:(fun (name, id) -> `List [ `String name; `Int id ])
      ~decode:(function
        | `List [ `String name; `Int id ] -> Ok (name, id)
        | _ -> Error "expected [name, id]")
  in
  List.iter
    (fun key -> assert_equal (Ok key) (Page.read pair (Page.token pair key)))
    [ ("", 0); ("a", 1); ("ünï/cødé?&=", -42); (String.make 100 'x', max_int) ];
  let token = Page.token pair ("a", 1) in
  assert_bool "URL-safe"
    (String.for_all
       (fun c ->
         (c >= 'a' && c <= 'z')
         || (c >= 'A' && c <= 'Z')
         || (c >= '0' && c <= '9')
         || c = '-' || c = '_')
       token)

let test_of_rows _ =
  let p = Page.of_rows Page.int_cursor ~limit:3 ~key:Fun.id [ 1; 2; 3; 4 ] in
  assert_equal [ 1; 2; 3 ] p.items;
  assert_equal (Some (Page.token Page.int_cursor 3)) p.next_cursor;
  let last = Page.of_rows Page.int_cursor ~limit:3 ~key:Fun.id [ 1; 2 ] in
  assert_equal None last.next_cursor;
  let empty = Page.of_rows Page.int_cursor ~limit:3 ~key:Fun.id [] in
  assert_equal [] empty.items

let () =
  run_test_tt_main
    ("page"
    >::: [
           "walk" >:: test_walk;
           "inputs" >:: test_inputs;
           "cursor" >:: test_cursor;
           "of_rows" >:: test_of_rows;
         ])
