(* The domain's hand-written wire codecs keep the law every response codec relies on:
   [of_yojson (to_yojson v) = Ok v], so a client decodes exactly what a server sent.
   Derived records inherit it from their fields; these are the fields. *)

open OUnit2

let round_trips name to_yojson of_yojson values =
  List.iter
    (fun value ->
      assert_equal ~msg:name (Ok value) (of_yojson (to_yojson value));
      assert_equal ~msg:(name ^ " through text") (Ok value)
        (of_yojson (Yojson.Safe.from_string (Yojson.Safe.to_string (to_yojson value)))))
    values

let parsed parse text =
  match parse text with
  | Ok value -> value
  | Error message -> assert_failure (text ^ ": " ^ message)

let ids = [ 0L; 1L; Int64.max_int ]

let test_ids _ =
  round_trips "Id" Id.to_yojson Id.of_yojson ids;
  round_trips "Entry_id" Entry_id.to_yojson Entry_id.of_yojson
    (List.map Entry_id.of_int64 ids);
  round_trips "Project_id" Project_id.to_yojson Project_id.of_yojson
    (List.map Project_id.of_int64 ids);
  round_trips "Team_id" Team_id.to_yojson Team_id.of_yojson
    (List.map Team_id.of_int64 ids);
  round_trips "User_id" User_id.to_yojson User_id.of_yojson
    (List.map User_id.of_int64 ids)

let test_string_values _ =
  round_trips "Email" Email.to_yojson Email.of_yojson
    [ parsed Email.parse "ada@example.com" ];
  round_trips "Username" Username.to_yojson Username.of_yojson
    [ parsed Username.parse "ada" ];
  round_trips "Entry_name" Entry_name.to_yojson Entry_name.of_yojson
    [ parsed Entry_name.parse "checkout-flags" ];
  round_trips "Tag_name" Tag_name.to_yojson Tag_name.of_yojson
    [ parsed Tag_name.parse "prod" ];
  round_trips "Project_slug" Project_slug.to_yojson Project_slug.of_yojson
    [ parsed Project_slug.parse "web" ];
  round_trips "Team_slug" Team_slug.to_yojson Team_slug.of_yojson
    [ parsed Team_slug.parse "core" ]

let test_enums _ =
  round_trips "Entry_kind" Entry_kind.to_yojson Entry_kind.of_yojson Entry_kind.all;
  round_trips "Entry_format" Entry_format.to_yojson Entry_format.of_yojson
    Entry_format.all;
  round_trips "Entry_visibility" Entry_visibility.to_yojson Entry_visibility.of_yojson
    Entry_visibility.all;
  round_trips "Entry_status" Entry_status.to_yojson Entry_status.of_yojson
    Entry_status.all

(* [Timestamp.to_string] keeps microseconds, so instants at that precision round-trip;
   finer ones are documented as truncated. *)
let test_timestamps _ =
  let at ~days ~microseconds =
    match
      Ptime.of_span
        (Ptime.Span.v (days, Int64.mul (Int64.of_int microseconds) 1_000_000L))
    with
    | Some time -> time
    | None -> assert_failure "time out of range"
  in
  round_trips "Timestamp" Timestamp.to_yojson Timestamp.of_yojson
    [
      Ptime.epoch;
      at ~days:0 ~microseconds:1_500_000;
      at ~days:19_675 ~microseconds:43_200_123_456;
    ]

let () =
  run_test_tt_main
    ("wire codecs"
    >::: [
           "ids" >:: test_ids;
           "string values" >:: test_string_values;
           "enums" >:: test_enums;
           "timestamps" >:: test_timestamps;
         ])
