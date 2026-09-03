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
    try
      Yojson.Safe.from_string body |> decoder
      |> Result.map_error (fun message -> Request_error.Malformed_body message)
      |> Lwt.return
    with Yojson.Json_error message ->
      Lwt_result.fail (Request_error.Malformed_body message)
