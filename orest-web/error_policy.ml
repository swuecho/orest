let json ~status value = Http.json ~status (Yojson.Safe.to_string value)
let unprocessable_entity = Http.int_to_status 422

let infrastructure_failure kind =
  App_error.infrastructure_failure ~component:"" ~operation:"" ~kind ~diagnostic:""

(* The HTTP status of an application error is a framework decision shared by every API
   surface. Individual APIs choose only how the error body is rendered. A case bundles a
   status with the description documented for it, so the runtime response and the OpenAPI
   catalogue read from one value and cannot drift.

   [Method_not_allowed] is a server-level routing outcome rather than an operation
   outcome, so the router answers it directly and it is deliberately absent from the
   per-operation catalogue. *)
type error_case = { case_status : Http.status; case_description : string }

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
type registry = (string * Http.status * string) list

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

(* A stable, machine-readable identifier for each error case. Clients branch on it, so
   it is derived from the error constructor rather than from the diagnostic text, and it
   never carries server-side detail. A registered application error uses its registered
   name; an unregistered one is answered as [internal_error] to match its status. *)
let error_code ?(registry = empty_registry) : App_error.t -> string = function
  | App_error.Invalid_input _ -> "invalid_input"
  | App_error.Missing_token | App_error.Unauthorized | App_error.Invalid_credentials ->
      "unauthorized"
  | App_error.Forbidden _ -> "forbidden"
  | App_error.Conflict _ -> "conflict"
  | App_error.Not_found _ -> "not_found"
  | App_error.Method_not_allowed _ -> "method_not_allowed"
  | App_error.Too_many_requests -> "too_many_requests"
  | App_error.Infrastructure_failure
      { kind = App_error.Unavailable | App_error.Timeout; _ } ->
      "unavailable"
  | App_error.Infrastructure_failure
      { kind = App_error.Constraint_violation _ | App_error.Unexpected; _ } ->
      "internal_error"
  | App_error.Application_error { name; _ } -> (
      match find name registry with Some _ -> name | None -> "internal_error")

(* Register before endpoints are built so the generated document includes the response.
   A name may be registered once; re-registering it with different metadata is a
   construction error rather than a silent override. *)
let register registry ~name ~status ~description =
  match find name registry with
  | None -> registry @ [ (name, status, description) ]
  | Some (_, existing_status, existing_description)
    when Http.status_to_int existing_status = Http.status_to_int status
         && String.equal existing_description description ->
      registry
  | Some _ ->
      invalid_arg
        (Printf.sprintf "error %S is already registered with a different status" name)

let by_status entries =
  entries
  |> List.sort_uniq (fun (left, _) (right, _) ->
      compare (Http.status_to_int left) (Http.status_to_int right))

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
let error_catalogue ?(registry = empty_registry) ?status () =
  let custom =
    List.map (fun (name, _, _) -> App_error.application ~name ~message:"") registry
  in
  representative_errors @ custom
  |> List.map (fun error ->
      let default_status, description = documented_error registry error in
      let status =
        match status with Some status -> status error | None -> default_status
      in
      (status, description))
  |> by_status

(* A request error's status is also a framework decision; the case holds the description
   documented for it. *)
type request_error_case = {
  request_case_status : Http.status;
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
    request_case_description = "Content type is not supported";
  }

let classify_request_error : Request_error.t -> request_error_case = function
  | Request_error.Malformed_body _ -> malformed_body_case
  | Request_error.Payload_too_large -> payload_too_large_case
  | Request_error.Unsupported_media_type -> unsupported_media_type_case

let documented_request_error error =
  let case = classify_request_error error in
  (case.request_case_status, case.request_case_description)

let status_of_request_error error = (classify_request_error error).request_case_status

let request_error_code : Request_error.t -> string = function
  | Request_error.Malformed_body _ -> "malformed_body"
  | Request_error.Payload_too_large -> "payload_too_large"
  | Request_error.Unsupported_media_type -> "unsupported_media_type"

let representative_request_errors =
  [
    Request_error.malformed "";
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

(* The core logs through its own source; the server's [Logs] reporter (installed by
   [Server.run] when none is set) prints it with everything else. *)
let log_source = Logs.Src.create "orest.web" ~doc:"orest-web endpoint failures"

module Log = (val Logs.src_log log_source : Logs.LOG)

let log_infrastructure_failure request (failure : App_error.infrastructure_failure) =
  let correlation =
    match Http.request_id request with Some id -> "[" ^ id ^ "] " | None -> ""
  in
  Log.err (fun log ->
      log "%s%s operation %s failed (%s): %s" correlation failure.component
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
  | Request_error.Malformed_body { message; _ } -> message
  | Request_error.Payload_too_large -> "request body is too large"
  | Request_error.Unsupported_media_type ->
      "content type is not supported by this operation"

let detail ({ Validation.field; message } : Validation.error) =
  `Assoc [ ("field", `String field); ("message", `String message) ]

(* Validation failures keep their structure under [details] so clients can attach each
   message to its field; [error] stays a single readable summary and [code] is the stable
   value a client branches on. *)
let error_body ?code ?(details = []) message =
  let code_fields =
    match code with Some code -> [ ("code", `String code) ] | None -> []
  in
  let detail_fields =
    match details with
    | [] -> []
    | details -> [ ("details", `List (List.map detail details)) ]
  in
  `Assoc (("error", `String message) :: (code_fields @ detail_fields))

(* The codes the framework itself can produce. [method_not_allowed] is answered by the
   router rather than an operation, so it appears in the body but not in a per-operation
   catalogue. Request errors share this body schema, so their codes are listed too. *)
let framework_error_codes =
  [
    "invalid_input";
    "unauthorized";
    "forbidden";
    "conflict";
    "not_found";
    "method_not_allowed";
    "too_many_requests";
    "unavailable";
    "internal_error";
  ]

let request_error_codes =
  [ "malformed_body"; "payload_too_large"; "unsupported_media_type" ]

let error_codes ?(registry = empty_registry) () =
  let registered = List.map (fun (name, _, _) -> name) registry in
  List.sort_uniq String.compare
    (framework_error_codes @ request_error_codes @ registered)

let code_schema codes =
  `Assoc
    [
      ("type", `String "string");
      ("enum", `List (List.map (fun code -> `String code) codes));
    ]

(* The schema of the default error body, for the OpenAPI catalogue of endpoints that keep
   the default policy. [code] is a closed set of literals so a generated client gets a
   union it can switch on exhaustively. *)
let error_schema ?(registry = empty_registry) () =
  `Assoc
    [
      ("type", `String "object");
      ( "properties",
        `Assoc
          [
            ("error", `Assoc [ ("type", `String "string") ]);
            ("code", code_schema (error_codes ~registry ()));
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
      ("required", `List [ `String "error"; `String "code" ]);
      ("additionalProperties", `Bool false);
      ("x-component-name", `String "ErrorMessage");
    ]

(* The framework's default bodies: [{"error", "code"}], plus [details] for validation
   failures and for a body whose fields do not have the documented shape, so clients can
   attach each message to its field. *)
let default_error_body ~registry error =
  let code = error_code ~registry error in
  match error with
  | App_error.Invalid_input details -> error_body ~code ~details (error_message error)
  | error -> error_body ~code (error_message error)

let default_request_error_body error =
  let details =
    match error with
    | Request_error.Malformed_body { details; _ } -> details
    | Request_error.Payload_too_large | Request_error.Unsupported_media_type -> []
  in
  error_body ~code:(request_error_code error) ~details (request_error_message error)

let documented ~schema catalogue =
  List.map
    (fun (status, description) ->
      Response.documented ~schema
        ~status:(string_of_int (Http.status_to_int status))
        ~description ())
    catalogue

(* How an API surface documents and renders errors. The body and the status are each one
   function, used both to answer and to document, so the contract and the server cannot
   disagree. *)
type t = {
  explicit_responses : bool;
  error_responses : Response.t list;
  request_error_responses : Response.t list;
  respond_error : Http.request -> App_error.t -> Http.response;
  respond_request_error : Http.request -> Request_error.t -> Http.response;
}

let make ?(registry = empty_registry) ?schema
    ?(error_body = default_error_body ~registry)
    ?(error_status = status_of_error ~registry)
    ?(request_error_body = default_request_error_body)
    ?(request_error_status = status_of_request_error) ?error_responses
    ?(respond = fun _request _error -> None)
    ?(respond_request_error = fun _request _error -> None) () =
  let schema =
    match schema with Some schema -> schema | None -> error_schema ~registry ()
  in
  let explicit_responses, error_responses =
    match error_responses with
    | Some responses -> (true, responses)
    | None ->
        (false, documented ~schema (error_catalogue ~registry ~status:error_status ()))
  in
  {
    explicit_responses;
    error_responses;
    request_error_responses =
      documented ~schema (request_error_catalogue ~status:request_error_status ());
    (* The hooks answer after logging, so an HTML application that renders its own
       500 page still records the infrastructure failure behind it. *)
    respond_error =
      (fun request error ->
        log_error request error;
        match respond request error with
        | Some response -> response
        | None -> json ~status:(error_status error) (error_body error));
    respond_request_error =
      (fun request error ->
        match respond_request_error request error with
        | Some response -> response
        | None -> json ~status:(request_error_status error) (request_error_body error));
  }

let respond_error policy = policy.respond_error
let respond_request_error policy = policy.respond_request_error

let error_responses ?security policy =
  match (security, policy.explicit_responses) with
  | Some Api_contract.No_security, false ->
      List.filter
        (fun (response : Response.t) -> not (List.mem response.status [ "401"; "403" ]))
        policy.error_responses
  | _ -> policy.error_responses

let request_error_responses policy = policy.request_error_responses

let filter_statuses keep policy =
  {
    policy with
    explicit_responses = true;
    error_responses =
      List.filter
        (fun (response : Response.t) -> keep response.status)
        policy.error_responses;
  }

let document_unauthorized policy =
  filter_statuses (fun status -> not (String.equal status "403")) policy

(* [guard policy handler] is an exception boundary: an exception escaping the handler is
   logged and rendered by [policy] as an unexpected infrastructure failure, so no
   server's default error page is ever shown. [Lwt.Canceled] is not an application
   failure and propagates unchanged. Endpoints wrap their own handlers to label failures
   with the operation id; a server interpreter wraps its whole stack the same way. *)
let guard policy ~component ~operation handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          Lwt.return
            (policy.respond_error request
               (App_error.infrastructure_failure ~component ~operation
                  ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn))))
