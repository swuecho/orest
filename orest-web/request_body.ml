open Lwt.Syntax

let default_max_json_body_bytes = 1_048_576

let json_body_limit : int Dream.field =
  Dream.new_field ~name:"json_body_limit" ~show_value:string_of_int ()

(* Installed once in the composition root, so the configured limit reaches every endpoint
   without being threaded through each builder. Endpoints built without it fall back to
   [default_max_json_body_bytes]. *)
let limit_json_body ~max_bytes inner request =
  Dream.set_field request json_body_limit max_bytes;
  inner request

let json_body_limit_for request =
  Option.value
    (Dream.field request json_body_limit)
    ~default:default_max_json_body_bytes

let is_json_content_type request =
  match Dream.header request "Content-Type" with
  | None -> false
  | Some value ->
      value |> String.split_on_char ';' |> List.hd |> String.trim
      |> String.lowercase_ascii
      |> String.equal "application/json"

let content_length_exceeds ~max_bytes request =
  match Dream.header request "Content-Length" with
  | Some value -> (
      match int_of_string_opt value with
      | Some length -> length > max_bytes
      | None -> false)
  | None -> false

let read_body ~max_bytes request =
  let stream = Dream.body_stream request in
  let buffer = Buffer.create (min max_bytes 4096) in
  let rec read size =
    let* chunk = Dream.read stream in
    match chunk with
    | None -> Lwt.return (Ok (Buffer.contents buffer))
    | Some chunk ->
        let size = size + String.length chunk in
        if size > max_bytes then
          let* () = Dream.close stream in
          Lwt.return (Error Request_error.Payload_too_large)
        else begin
          Buffer.add_string buffer chunk;
          read size
        end
  in
  read 0

let decode_json decoder body =
  try
    Yojson.Safe.from_string body |> decoder
    |> Result.map_error (fun message -> Request_error.Malformed_body message)
  with Yojson.Json_error message -> Error (Request_error.Malformed_body message)

let decode_body ?max_bytes decoder request =
  let max_bytes =
    match max_bytes with Some bytes -> bytes | None -> json_body_limit_for request
  in
  if not (is_json_content_type request) then
    Lwt.return (Error Request_error.Unsupported_media_type)
  else if content_length_exceeds ~max_bytes request then
    Lwt.return (Error Request_error.Payload_too_large)
  else
    let open Lwt_result.Syntax in
    let* body = read_body ~max_bytes request in
    Lwt.return (decode_json decoder body)

(* A client sends no body either by omitting [Content-Length]/[Transfer-Encoding] or by
   sending [Content-Length: 0]. Without a JSON content type that is an absent optional
   body rather than an unsupported media type. An empty body with a JSON content type is
   also treated as absent, so [{}] and no body can be distinguished from malformed JSON. *)
let body_is_absent request =
  match Dream.header request "Content-Length" with
  | Some length -> String.equal (String.trim length) "0"
  | None -> Option.is_none (Dream.header request "Transfer-Encoding")

let decode_optional_body ?max_bytes decoder request =
  let max_bytes =
    match max_bytes with Some bytes -> bytes | None -> json_body_limit_for request
  in
  if body_is_absent request && not (is_json_content_type request) then
    Lwt.return (Ok None)
  else if not (is_json_content_type request) then
    Lwt.return (Error Request_error.Unsupported_media_type)
  else if content_length_exceeds ~max_bytes request then
    Lwt.return (Error Request_error.Payload_too_large)
  else
    let open Lwt_result.Syntax in
    let* body = read_body ~max_bytes request in
    if String.trim body = "" then Lwt.return (Ok None)
    else Lwt.return (Result.map Option.some (decode_json decoder body))
