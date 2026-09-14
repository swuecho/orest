let json ~status value = Dream.json ~status (Yojson.Safe.to_string value)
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
  | App_error.Method_not_allowed _ -> (`Method_Not_Allowed, "Method is not allowed")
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
   new branch must also add a representative here for its status to be documented.

   [Method_not_allowed] is a server-level routing outcome rather than an operation
   outcome, so the router answers it directly and it is deliberately absent from the
   per-operation catalogue. *)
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

let log_infrastructure_failure request (failure : App_error.infrastructure_failure) =
  let correlation =
    match Request_id.current request with Some id -> "[" ^ id ^ "] " | None -> ""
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
  | App_error.Not_found _ | App_error.Method_not_allowed _ ->
      ()

let error_responder ?(status = status_of_error) ~body request error =
  log_error request error;
  json ~status:(status error) (body error)

let request_error_responder ?(status = status_of_request_error) ~body _request error =
  json ~status:(status error) (body error)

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
  | App_error.Method_not_allowed methods ->
      "method not allowed; allowed: " ^ String.concat ", " methods
  | App_error.Infrastructure_failure _ -> "internal server error"

let request_error_message = function
  | Request_error.Malformed_body message -> message
  | Request_error.Payload_too_large -> "request body is too large"
  | Request_error.Unsupported_media_type -> "content type must be application/json"

let detail ({ Validation.field; message } : Validation.error) =
  `Assoc [ ("field", `String field); ("message", `String message) ]

(* Validation failures keep their structure under [details] so clients can attach each
   message to its field; [error] stays a single readable summary. *)
let error_body ?(details = []) message =
  `Assoc
    (("error", `String message)
    ::
    (match details with
    | [] -> []
    | details -> [ ("details", `List (List.map detail details)) ]))

(* The schema of the default error body, for the OpenAPI catalogue of endpoints that keep
   the default policy. *)
let error_schema =
  `Assoc
    [
      ("type", `String "object");
      ( "properties",
        `Assoc
          [
            ("error", `Assoc [ ("type", `String "string") ]);
            ( "details",
              `Assoc
                [
                  ("type", `String "array");
                  ( "items",
                    `Assoc
                      [
                        ("type", `String "object");
                        ( "properties",
                          `Assoc
                            [
                              ("field", `Assoc [ ("type", `String "string") ]);
                              ("message", `Assoc [ ("type", `String "string") ]);
                            ] );
                        ("required", `List [ `String "field"; `String "message" ]);
                        ("additionalProperties", `Bool false);
                      ] );
                ] );
          ] );
      ("required", `List [ `String "error" ]);
      ("additionalProperties", `Bool false);
      ("x-component-name", `String "ErrorMessage");
    ]

let respond_error request error =
  let body = function
    | App_error.Invalid_input details as error ->
        error_body ~details (error_message error)
    | error -> error_body (error_message error)
  in
  error_responder ~body request error

let respond_request_error request error =
  request_error_responder
    ~body:(fun error -> error_body (request_error_message error))
    request error

(* [guard handler] is the top-level exception boundary: an exception escaping any
   handler, middleware, or route is logged and rendered by [respond] as an unexpected
   infrastructure failure, so Dream's default error page is never shown. [Lwt.Canceled]
   is not an application failure and propagates unchanged. Endpoints additionally wrap
   their own handlers to label failures with the operation id. *)
let guard ?(respond = respond_error) ~component ~operation handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          respond request
            (App_error.infrastructure_failure ~component ~operation
               ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)))
