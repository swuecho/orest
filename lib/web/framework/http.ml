open Lwt.Syntax

let json ?(status = `OK) value = Dream.json ~status (Yojson.Safe.to_string value)

let error ?(status = `Bad_Request) message =
  json ~status (`Assoc [ ("error", `String message) ])

let unprocessable_entity = Dream.int_to_status 422

let infrastructure_status = function
  | App_error.Unavailable | App_error.Timeout -> `Service_Unavailable
  | App_error.Constraint_violation _ | App_error.Unexpected -> `Internal_Server_Error

(* The HTTP status of an application error is a framework decision shared by every API
   surface. Individual APIs choose only how the error body is rendered. *)
let status_of_error = function
  | App_error.Invalid_input _ -> unprocessable_entity
  | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials ->
      `Unauthorized
  | App_error.Forbidden _ -> `Forbidden
  | App_error.Conflict _ -> `Conflict
  | App_error.Not_found _ -> `Not_Found
  | App_error.Infrastructure_failure failure -> infrastructure_status failure.kind

let status_of_request_error = function
  | Request_error.Malformed_body _ -> `Bad_Request
  | Request_error.Payload_too_large -> `Payload_Too_Large
  | Request_error.Unsupported_media_type -> `Unsupported_Media_Type

let log_infrastructure_failure request (failure : App_error.infrastructure_failure) =
  Dream.error (fun log ->
      log ~request "%s operation %s failed (%s): %s" failure.component failure.operation
        (App_error.infrastructure_kind_name failure.kind)
        failure.diagnostic)

let log_error request = function
  | App_error.Infrastructure_failure failure ->
      log_infrastructure_failure request failure
  | App_error.Invalid_input _ | App_error.Missing_token | App_error.Unauthorized
  | App_error.Invalid_credentials | App_error.Forbidden _ | App_error.Conflict _
  | App_error.Not_found _ ->
      ()

let error_responder ?(status = status_of_error) ~body request error =
  log_error request error;
  json ~status:(status error) (body error)

let request_error_responder ?(status = status_of_request_error) ~body _request error =
  json ~status:(status error) (body error)

let max_json_body_bytes =
  match Sys.getenv_opt "MAX_JSON_BODY_BYTES" with
  | None -> 1_048_576
  | Some value -> (
      match int_of_string_opt value with
      | Some bytes when bytes > 0 -> bytes
      | _ -> invalid_arg "MAX_JSON_BODY_BYTES must be a positive integer")

let error_message = function
  | App_error.Invalid_input errors ->
      errors
      |> List.map (fun ({ Validation.field; message } : Validation.error) ->
          field ^ " " ^ message)
      |> String.concat ", "
  | App_error.Missing_token | App_error.Unauthorized -> "unauthorized"
  | App_error.Invalid_credentials -> "invalid credentials"
  | App_error.Forbidden resource -> resource ^ " forbidden"
  | App_error.Conflict resource -> resource ^ " conflict"
  | App_error.Not_found message -> message
  | App_error.Infrastructure_failure _ -> "internal server error"

let request_error_message = function
  | Request_error.Malformed_body message -> message
  | Request_error.Payload_too_large -> "request body is too large"
  | Request_error.Unsupported_media_type -> "content type must be application/json"

let error_body message = `Assoc [ ("error", `String message) ]

let respond_error request error =
  error_responder ~body:(fun error -> error_body (error_message error)) request error

let respond_request_error request error =
  request_error_responder
    ~body:(fun error -> error_body (request_error_message error))
    request error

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

let decode_body ?(max_bytes = max_json_body_bytes) decoder request =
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
