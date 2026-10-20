(* HTML form bodies as browsers send them: URL-encoded fields with repeated Rails-style
   names, and multipart bodies with a field, a binary file, and an empty file input. *)

open OUnit2

let expect_ok = function
  | Ok value -> value
  | Error message -> assert_failure ("unexpected error: " ^ message)

let printer (form : Form_data.t) =
  String.concat "; "
    (List.map (fun (name, value) -> Printf.sprintf "%s=%S" name value) form.fields
    @ List.map
        (fun (file : Form_data.file) ->
          Printf.sprintf "%s:%S(%s,%d bytes)" file.name file.filename file.content_type
            (String.length file.data))
        form.files)

let test_urlencoded_order_and_repeats _ =
  let form =
    Form_data.parse_urlencoded
      "user%5Bname%5D=Ada+Lovelace&user%5Bids%5D%5B%5D=1&user%5Bids%5D%5B%5D=2&&flag&q=a%26b%3Dc"
    |> expect_ok
  in
  assert_equal ~printer
    {
      Form_data.fields =
        [
          ("user[name]", "Ada Lovelace");
          ("user[ids][]", "1");
          ("user[ids][]", "2");
          ("flag", "");
          ("q", "a&b=c");
        ];
      files = [];
    }
    form;
  assert_equal ~printer Form_data.empty (expect_ok (Form_data.parse_urlencoded ""))

let test_urlencoded_rejects_bad_escapes _ =
  List.iter
    (fun body ->
      match Form_data.parse_urlencoded body with
      | Error _ -> ()
      | Ok _ -> assert_failure ("accepted " ^ body))
    [ "a=%"; "a=%4"; "a=%zz"; "%G0=b" ]

let boundary = "----WebKitFormBoundary7MA4YWxkTrZu0gW"

(* Bytes a naive parser would trip on: CR, LF, a dash run, NUL, and high bytes. *)
let png = "\137PNG\r\n\026\n\000\000\000\rIHDR--\r\n--\255\254"

let browser_body =
  String.concat "\r\n"
    [
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="message[body]"|};
      "";
      "Hello, room";
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="message[attachment]"; filename="pixel.png"|};
      "Content-Type: image/png";
      "";
      png;
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="user[avatar]"; filename=""|};
      "Content-Type: application/octet-stream";
      "";
      "";
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="tags[]"|};
      "";
      "a";
      "--" ^ boundary;
      {|Content-Disposition: form-data; name="tags[]"|};
      "";
      "b";
      "--" ^ boundary ^ "--";
      "";
    ]

let test_multipart_browser_body _ =
  let content_type = Printf.sprintf {|multipart/form-data; boundary="%s"|} boundary in
  let boundary =
    match Form_data.multipart_boundary content_type with
    | Some boundary -> boundary
    | None -> assert_failure "no boundary in a quoted Content-Type parameter"
  in
  let form = Form_data.parse_multipart ~boundary browser_body |> expect_ok in
  assert_equal ~printer
    {
      Form_data.fields =
        [ ("message[body]", "Hello, room"); ("tags[]", "a"); ("tags[]", "b") ];
      files =
        [
          {
            name = "message[attachment]";
            filename = "pixel.png";
            content_type = "image/png";
            data = png;
          };
          {
            name = "user[avatar]";
            filename = "";
            content_type = "application/octet-stream";
            data = "";
          };
        ];
    }
    form

let test_multipart_preamble_and_defaults _ =
  let body =
    "ignored preamble\r\n\
     --b\r\n\
     content-disposition: form-data; name=file; filename=\"C:\\\\x\\y.txt\"\r\n\
     \r\n\
     raw\r\n\
     --b--\r\n\
     epilogue"
  in
  let form = Form_data.parse_multipart ~boundary:"b" body |> expect_ok in
  assert_equal ~printer
    {
      Form_data.fields = [];
      files =
        [
          {
            name = "file";
            filename = {|C:\x\y.txt|};
            content_type = "application/octet-stream";
            data = "raw";
          };
        ];
    }
    form

let test_multipart_rejects_malformed_bodies _ =
  List.iter
    (fun (label, body) ->
      match Form_data.parse_multipart ~boundary:"b" body with
      | Error _ -> ()
      | Ok _ -> assert_failure ("accepted " ^ label))
    [
      ("no delimiter", "just text");
      ("no closing delimiter", "--b\r\nContent-Disposition: form-data; name=a\r\n\r\nx");
      ("no blank line", "--b\r\nContent-Disposition: form-data; name=a\r\n--b--\r\n");
      ("no disposition", "--b\r\nContent-Type: text/plain\r\n\r\nx\r\n--b--\r\n");
      ("no name", "--b\r\nContent-Disposition: form-data\r\n\r\nx\r\n--b--\r\n");
      ( "not form-data",
        "--b\r\nContent-Disposition: attachment; name=a\r\n\r\nx\r\n--b--\r\n" );
    ]

let test_multipart_boundary_parameter _ =
  assert_equal (Some "abc")
    (Form_data.multipart_boundary "multipart/form-data; boundary=abc");
  assert_equal (Some "a b")
    (Form_data.multipart_boundary "Multipart/Form-Data;charset=utf-8; BOUNDARY=\"a b\"");
  assert_equal None (Form_data.multipart_boundary "multipart/form-data");
  assert_equal None (Form_data.multipart_boundary "application/json; boundary=abc")

let test_encode_round_trips _ =
  let fields =
    [ ("user[ids][]", "1"); ("user[ids][]", "2"); ("note", "a & b = c+d é") ]
  in
  let content_type, body = Form_data.encode { Form_data.fields; files = [] } in
  assert_equal Form_data.urlencoded content_type;
  assert_equal ~printer
    { Form_data.fields; files = [] }
    (expect_ok (Form_data.parse_urlencoded body));
  let form =
    {
      Form_data.fields = ("say \"hi\"\\", "line\r\nbreak") :: fields;
      files =
        [
          {
            name = "upload";
            filename = "a\"b.png";
            content_type = "image/png";
            data = png;
          };
          {
            name = "empty";
            filename = "";
            content_type = "application/octet-stream";
            data = "";
          };
        ];
    }
  in
  let content_type, body = Form_data.encode form in
  let boundary =
    match Form_data.multipart_boundary content_type with
    | Some boundary -> boundary
    | None -> assert_failure ("no boundary in " ^ content_type)
  in
  assert_equal ~printer form (expect_ok (Form_data.parse_multipart ~boundary body));
  (* A given boundary is used as is, quoted when it is not a plain token. *)
  let content_type, _ = Form_data.encode ~boundary:"x y" form in
  assert_equal {|multipart/form-data; boundary="x y"|} content_type

(* The generated boundary never occurs in the content it delimits. *)
let test_generated_boundary_avoids_content _ =
  let content_type, body =
    Form_data.encode
      {
        Form_data.fields = [ ("a", "--orest-form-") ];
        files =
          [ { name = "f"; filename = "f"; content_type = "text/plain"; data = "x" } ];
      }
  in
  match Form_data.multipart_boundary content_type with
  | None -> assert_failure "no boundary"
  | Some boundary ->
      assert_bool "the boundary is long enough to be unlikely"
        (String.length boundary > 20);
      assert_equal ~printer
        {
          Form_data.fields = [ ("a", "--orest-form-") ];
          files =
            [ { name = "f"; filename = "f"; content_type = "text/plain"; data = "x" } ];
        }
        (expect_ok (Form_data.parse_multipart ~boundary body))

let () =
  run_test_tt_main
    ("form data"
    >::: [
           "urlencoded order and repeats" >:: test_urlencoded_order_and_repeats;
           "urlencoded rejects bad escapes" >:: test_urlencoded_rejects_bad_escapes;
           "multipart browser body" >:: test_multipart_browser_body;
           "multipart preamble and defaults" >:: test_multipart_preamble_and_defaults;
           "multipart rejects malformed bodies"
           >:: test_multipart_rejects_malformed_bodies;
           "multipart boundary parameter" >:: test_multipart_boundary_parameter;
           "encode round trips" >:: test_encode_round_trips;
           "generated boundary avoids content"
           >:: test_generated_boundary_avoids_content;
         ])
