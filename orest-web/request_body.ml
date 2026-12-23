open Lwt.Syntax

let default_max_json_body_bytes = 1_048_576

(* The server's configured limit arrives on the request, so it reaches every endpoint
   without being threaded through each builder. A request without one falls back to
   [default_max_json_body_bytes]. An endpoint's own limit, passed as [max_bytes], wins
   over both, which is how an upload endpoint accepts more than the JSON limit. *)
let body_limit_for ?max_bytes request =
  match max_bytes with
  | Some bytes -> bytes
  | None -> Option.value (Http.body_limit request) ~default:default_max_json_body_bytes

(* The media type of the request, without parameters, lower-cased. *)
let media_type request =
  Option.map
    (fun value ->
      value |> String.split_on_char ';' |> List.hd |> String.trim
      |> String.lowercase_ascii)
    (Http.header request "Content-Type")

let content_length_exceeds ~max_bytes request =
  match Http.header request "Content-Length" with
  | Some value -> (
      match int_of_string_opt value with
      | Some length -> length > max_bytes
      | None -> false)
  | None -> false

let read_body ~max_bytes request =
  if content_length_exceeds ~max_bytes request then
    Lwt.return (Error Request_error.Payload_too_large)
  else
    let stream = Http.body request in
    let buffer = Buffer.create (min max_bytes 4096) in
    let rec read size =
      let* chunk = stream.read () in
      match chunk with
      | None -> Lwt.return (Ok (Buffer.contents buffer))
      | Some chunk ->
          let size = size + String.length chunk in
          if size > max_bytes then
            let* () = stream.close () in
            Lwt.return (Error Request_error.Payload_too_large)
          else begin
            Buffer.add_string buffer chunk;
            read size
          end
    in
    read 0

(* A client sends no body either by omitting [Content-Length]/[Transfer-Encoding] or by
   sending [Content-Length: 0]. Without an accepted content type that is an absent
   optional body rather than an unsupported media type. An empty body with an accepted
   content type is also treated as absent, so [{}] and no body can be distinguished
   from malformed input. *)
let body_is_absent request =
  match Http.header request "Content-Length" with
  | Some length -> String.equal (String.trim length) "0"
  | None -> Option.is_none (Http.header request "Transfer-Encoding")

(* One reader for every media: check the content type, the declared length, and the
   streamed length, then parse. [parse] receives the whole body, and its error is a
   malformed body. [absent] is what an optional body yields when the request has
   none; a required body has no such value. *)
let read ?max_bytes ~absent ~accepts ~parse request =
  let max_bytes = body_limit_for ?max_bytes request in
  let accepted =
    match media_type request with Some media -> accepts media | None -> false
  in
  match absent with
  | Some absent when body_is_absent request && not accepted -> Lwt.return (Ok absent)
  | _ when not accepted -> Lwt.return (Error Request_error.Unsupported_media_type)
  | _ when content_length_exceeds ~max_bytes request ->
      Lwt.return (Error Request_error.Payload_too_large)
  | _ -> (
      let open Lwt_result.Syntax in
      let* body = read_body ~max_bytes request in
      match absent with
      | Some absent when String.trim body = "" -> Lwt.return (Ok absent)
      | _ -> Lwt.return (parse body |> Result.map_error Request_error.malformed))

let parse_json decoder body =
  match Yojson.Safe.from_string body with
  | json -> decoder json
  | exception Yojson.Json_error message ->
      (* Yojson puts the position and the reason on lines of their own. *)
      Error ("invalid JSON: " ^ String.concat " " (String.split_on_char '\n' message))

let is_json media = String.equal media "application/json"

let is_form media =
  String.equal media Form_data.urlencoded || String.equal media Form_data.multipart

let parse_form request decoder body =
  let form =
    match media_type request with
    | Some media when String.equal media Form_data.urlencoded ->
        Form_data.parse_urlencoded body
    | Some _ | None -> (
        match
          Option.bind (Http.header request "Content-Type") Form_data.multipart_boundary
        with
        | Some boundary -> Form_data.parse_multipart ~boundary body
        | None -> Error "multipart body without a boundary")
  in
  Result.bind form decoder

let some parse body = Result.map Option.some (parse body)

let decode_body ?max_bytes decoder request =
  read ?max_bytes ~absent:None ~accepts:is_json ~parse:(parse_json decoder) request

let decode_optional_body ?max_bytes decoder request =
  read ?max_bytes ~absent:(Some None) ~accepts:is_json
    ~parse:(some (parse_json decoder))
    request

let decode_form ?max_bytes decoder request =
  read ?max_bytes ~absent:None ~accepts:is_form ~parse:(parse_form request decoder)
    request

let decode_optional_form ?max_bytes decoder request =
  read ?max_bytes ~absent:(Some None) ~accepts:is_form
    ~parse:(some (parse_form request decoder))
    request
