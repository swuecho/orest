let json ~status value = Dream.json ~status (Yojson.Safe.to_string value)
let unprocessable_entity = Dream.int_to_status 422

let infrastructure_failure kind =
  App_error.infrastructure_failure ~component:"" ~operation:"" ~kind ~diagnostic:""

(* The HTTP status of an application error is a framework decision shared by every API
   surface. Individual APIs choose only how the error body is rendered. A case bundles a
   status with the description documented for it, so the runtime response and the OpenAPI
   catalogue read from one value and cannot drift.

   [Method_not_allowed] is a server-level routing outcome rather than an operation
   outcome, so the router answers it directly and it is deliberately absent from the
   per-operation catalogue. *)
type error_case = { case_status : Dream.status; case_description : string }

let invalid_input_case =
  { case_status = unprocessable_entity; case_description = "Request validation failed" }

let authentication_case =
  { case_status = `Unauthorized; case_description = "Authentication failed" }

let forbidden_case =
  { case_status = `Forbidden; case_description = "Operation is forbidden" }

let conflict_case =
  { case_status = `Conflict; case_description = "Resource already exists" }

let not_found_case =
  { case_status = `Not_Found; case_description = "Resource was not found" }

let method_not_allowed_case =
  { case_status = `Method_Not_Allowed; case_description = "Method is not allowed" }

(* Rate limiting is a server-level concern like [Method_not_allowed], so it is answered
   with a status but not listed in a per-operation catalogue. *)
let too_many_requests_case =
  { case_status = `Too_Many_Requests; case_description = "Too many requests" }

let unavailable_case =
  {
    case_status = `Service_Unavailable;
    case_description = "Infrastructure is unavailable";
  }

let internal_error_case =
  { case_status = `Internal_Server_Error; case_description = "Internal server error" }

(* Application-defined errors are described by an immutable value rather than by
   process-global state, so two APIs in one process cannot observe each other's
   registrations and a test needs no separate executable to avoid leaking one. *)
type registry = (string * Dream.status * string) list

let empty_registry : registry = []

let unregistered_application_case =
  { case_status = `Internal_Server_Error; case_description = "Internal server error" }

let find registration_name registry =
  List.find_opt (fun (name, _, _) -> String.equal name registration_name) registry

(* The exhaustive map from an error to its case. A new [App_error.t] constructor is a
   compile error here, so its response and catalogue entry cannot be forgotten. *)
let classify registry : App_error.t -> error_case = function
  | App_error.Invalid_input _ -> invalid_input_case
  | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials ->
      authentication_case
  | App_error.Forbidden _ -> forbidden_case
  | App_error.Conflict _ -> conflict_case
  | App_error.Not_found _ -> not_found_case
  | App_error.Method_not_allowed _ -> method_not_allowed_case
  | App_error.Too_many_requests -> too_many_requests_case
  | App_error.Infrastructure_failure
      { kind = App_error.Unavailable | App_error.Timeout; _ } ->
      unavailable_case
  | App_error.Infrastructure_failure
      { kind = App_error.Constraint_violation _ | App_error.Unexpected; _ } ->
      internal_error_case
  | App_error.Application_error { name; _ } -> (
      match find name registry with
      | Some (_, status, description) ->
          { case_status = status; case_description = description }
      | None -> unregistered_application_case)

let documented_error registry error =
  let case = classify registry error in
  (case.case_status, case.case_description)

let status_of_error ?(registry = empty_registry) error =
  (classify registry error).case_status

(* Register before endpoints are built so the generated document includes the response.
   A name may be registered once; re-registering it with different metadata is a
   construction error rather than a silent override. *)
let register registry ~name ~status ~description =
  match find name registry with
  | None -> registry @ [ (name, status, description) ]
  | Some (_, existing_status, existing_description)
    when Dream.status_to_int existing_status = Dream.status_to_int status
         && String.equal existing_description description ->
      registry
  | Some _ ->
      invalid_arg
        (Printf.sprintf "error %S is already registered with a different status" name)

let registered_errors registry =
  List.sort (fun (left, _, _) (right, _, _) -> String.compare left right) registry

let by_status entries =
  entries
  |> List.sort_uniq (fun (left, _) (right, _) ->
      compare (Dream.status_to_int left) (Dream.status_to_int right))

(* One representative per case. Statuses and descriptions are not repeated here: they
   come from [classify], so the catalogue is derived from the same decision the server
   answers with. [Method_not_allowed] is answered by the router, not an operation, and is
   deliberately absent. *)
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

(* Every distinct status an application error can produce, with its description,
   ordered by status code. Registered errors are appended, which is why a policy is built
   after registration. *)
let error_catalogue ?(registry = empty_registry) () =
  let custom =
    List.map (fun (name, _, _) -> App_error.application ~name ~message:"") registry
  in
  representative_errors @ custom |> List.map (documented_error registry) |> by_status

(* A request error's status is also a framework decision; the case holds the description
   documented for it. *)
type request_error_case = {
  request_case_status : Dream.status;
  request_case_description : string;
}

let malformed_body_case =
  {
    request_case_status = `Bad_Request;
    request_case_description = "Request body is malformed";
  }

let payload_too_large_case =
  {
    request_case_status = `Payload_Too_Large;
    request_case_description = "Request body is too large";
  }

let unsupported_media_type_case =
  {
    request_case_status = `Unsupported_Media_Type;
    request_case_description = "Content type is not application/json";
  }

let classify_request_error : Request_error.t -> request_error_case = function
  | Request_error.Malformed_body _ -> malformed_body_case
  | Request_error.Payload_too_large -> payload_too_large_case
  | Request_error.Unsupported_media_type -> unsupported_media_type_case

let documented_request_error error =
  let case = classify_request_error error in
  (case.request_case_status, case.request_case_description)

let status_of_request_error error = (classify_request_error error).request_case_status

let representative_request_errors =
  [
    Request_error.Malformed_body "";
    Request_error.Payload_too_large;
    Request_error.Unsupported_media_type;
  ]

(* The request-error catalogue for a status policy. An API that reassigns a status,
   for example to answer malformed JSON with 422, passes its own [status] and gets a
   catalogue that matches what it sends. *)
let request_error_catalogue ?status () =
  representative_request_errors
  |> List.map (fun error ->
      let default_status, description = documented_request_error error in
      let status =
        match status with Some status -> status error | None -> default_status
      in
      (status, description))
  |> by_status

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
  | App_error.Not_found _ | App_error.Method_not_allowed _ | App_error.Too_many_requests
  | App_error.Application_error _ ->
      ()

let error_responder ?(registry = empty_registry) ?(status = status_of_error ~registry)
    ~body request error =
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
  | App_error.Too_many_requests -> "too many requests"
  | App_error.Infrastructure_failure _ -> "internal server error"
  | App_error.Application_error { message; _ } -> message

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

let respond_error ?registry request error =
  let body = function
    | App_error.Invalid_input details as error ->
        error_body ~details (error_message error)
    | error -> error_body (error_message error)
  in
  error_responder ?registry ~body request error

let respond_request_error request error =
  request_error_responder
    ~body:(fun error -> error_body (request_error_message error))
    request error

(* [guard handler] is the top-level exception boundary: an exception escaping any
   handler, middleware, or route is logged and rendered by [respond] as an unexpected
   infrastructure failure, so Dream's default error page is never shown. [Lwt.Canceled]
   is not an application failure and propagates unchanged. Endpoints additionally wrap
   their own handlers to label failures with the operation id. *)
let guard ?(respond = fun request error -> respond_error request error) ~component
    ~operation handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          respond request
            (App_error.infrastructure_failure ~component ~operation
               ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)))
