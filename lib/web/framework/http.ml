open Lwt.Syntax

let json ?(status = `OK) value = Dream.json ~status (Yojson.Safe.to_string value)

let error ?(status = `Bad_Request) message =
  json ~status (`Assoc [ ("error", `String message) ])

let unprocessable_entity = Dream.int_to_status 422

(* The HTTP status of an application error is a framework decision shared by every API
   surface. Individual APIs choose only how the error body is rendered. One match owns
   both the status and the description documented for it, so the OpenAPI catalogue
   cannot drift from the responses actually sent. *)
let documented_error = function
  | App_error.Invalid_input _ -> (unprocessable_entity, "Request validation failed")
  | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials ->
      (`Unauthorized, "Authentication failed")
  | App_error.Forbidden _ -> (`Forbidden, "Operation is forbidden")
  | App_error.Conflict _ -> (`Conflict, "Resource already exists")
  | App_error.Not_found _ -> (`Not_Found, "Resource was not found")
  | App_error.Infrastructure_failure
      { kind = App_error.Unavailable | App_error.Timeout; _ } ->
      (`Service_Unavailable, "Infrastructure is unavailable")
  | App_error.Infrastructure_failure
      { kind = App_error.Constraint_violation _ | App_error.Unexpected; _ } ->
      (`Internal_Server_Error, "Internal server error")

let status_of_error error = fst (documented_error error)

let documented_request_error = function
  | Request_error.Malformed_body _ -> (`Bad_Request, "Request body is malformed")
  | Request_error.Payload_too_large -> (`Payload_Too_Large, "Request body is too large")
  | Request_error.Unsupported_media_type ->
      (`Unsupported_Media_Type, "Content type is not application/json")

let status_of_request_error error = fst (documented_request_error error)

let infrastructure_failure kind =
  App_error.infrastructure_failure ~component:"" ~operation:"" ~kind ~diagnostic:""

(* One representative per branch of [documented_error]. The match above is exhaustive,
   so a new [App_error.t] constructor must be given a status and description there; a
   new branch must also add a representative here for its status to be documented. *)
let representative_errors =
  [
    App_error.Invalid_input [];
    App_error.Missing_token;
    App_error.Forbidden "";
    App_error.Conflict "";
    App_error.Not_found "";
    infrastructure_failure App_error.Unavailable;
    infrastructure_failure App_error.Unexpected;
  ]

let representative_request_errors =
  [
    Request_error.Malformed_body "";
    Request_error.Payload_too_large;
    Request_error.Unsupported_media_type;
  ]

let catalogue ?status describe representatives =
  let status error =
    match status with Some status -> status error | None -> fst (describe error)
  in
  representatives
  |> List.map (fun error -> (status error, snd (describe error)))
  |> List.sort_uniq (fun (left, _) (right, _) ->
      compare (Dream.status_to_int left) (Dream.status_to_int right))

(* Every distinct status an application error can produce, with its description,
   ordered by status code. *)
let error_catalogue = catalogue documented_error representative_errors

(* The request-error catalogue for a status policy. An API that reassigns a status, as
   RealWorld does for malformed JSON, passes its own [status] and gets a catalogue that
   matches what it sends. *)
let request_error_catalogue ?status () =
  catalogue ?status documented_request_error representative_request_errors

let request_id_header = "X-Request-Id"

let request_id_field : string Dream.field =
  Dream.new_field ~name:"request_id" ~show_value:Fun.id ()

let request_id request = Dream.field request request_id_field
let random_state = lazy (Random.State.make_self_init ())

let generate_request_id () =
  let state = Lazy.force random_state in
  String.init 16 (fun _ -> "0123456789abcdef".[Random.State.int state 16])

(* Inbound ids are honoured only when they are short printable tokens, so a client cannot
   inject whitespace or control characters into log lines. *)
let acceptable_request_id value =
  let length = String.length value in
  length > 0 && length <= 128
  && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) value

(* Correlates one request across the infrastructure-failure log and the client's
   response. Installed outermost, so router 404s and error responses carry the id too. *)
let correlate inner request =
  let id =
    match Dream.header request request_id_header with
    | Some value when acceptable_request_id value -> value
    | _ -> generate_request_id ()
  in
  Dream.set_field request request_id_field id;
  let* response = inner request in
  Dream.set_header response request_id_header id;
  Lwt.return response

let log_infrastructure_failure request (failure : App_error.infrastructure_failure) =
  let correlation =
    match request_id request with Some id -> "[" ^ id ^ "] " | None -> ""
  in
  Dream.error (fun log ->
      log ~request "%s%s operation %s failed (%s): %s" correlation failure.component
        failure.operation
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

(* The schema of the default error body, for the OpenAPI catalogue of endpoints that keep
   the default policy. *)
let error_schema =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc [ ("error", `Assoc [ ("type", `String "string") ]) ]);
      ("required", `List [ `String "error" ]);
      ("additionalProperties", `Bool false);
      ("x-component-name", `String "ErrorMessage");
    ]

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
