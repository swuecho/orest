(* How an API surface documents and renders errors, shared by all of its endpoints. The
   public constructors are re-exported from {!Endpoint}. *)

open Endpoint_response
open Endpoint_types

type policy = {
  error_responses : response list;
  request_error_responses : response list;
  respond_error : error_responder;
  respond_request_error : request_error_responder;
}

let documented_responses ?schema catalogue =
  List.map
    (fun (status, description) ->
      response ?schema ~status:(status_string status) ~description ())
    catalogue

let error_responses ?schema ?(registry = Error_policy.empty_registry) () =
  let schema =
    match schema with
    | Some schema -> schema
    | None -> Error_policy.error_schema_for ~registry ()
  in
  documented_responses ~schema (Error_policy.error_catalogue ~registry ())

let request_error_responses ?schema ?(registry = Error_policy.empty_registry) ?status ()
    =
  let schema =
    match schema with
    | Some schema -> schema
    | None -> Error_policy.error_schema_for ~registry ()
  in
  documented_responses ~schema (Error_policy.request_error_catalogue ?status ())

let policy ?(error_responses = error_responses ())
    ?(request_error_responses = request_error_responses ())
    ?(respond_error = fun request error -> Error_policy.respond_error request error)
    ?(respond_request_error = Error_policy.respond_request_error) () =
  { error_responses; request_error_responses; respond_error; respond_request_error }

let json_policy ?request_error_status ?(registry = Error_policy.empty_registry) ?schema
    ~error_body ~request_error_body () =
  let schema =
    match schema with
    | Some schema -> schema
    | None -> Error_policy.error_schema_for ~registry ()
  in
  policy
    ~error_responses:(error_responses ~schema ~registry ())
    ~request_error_responses:
      (request_error_responses ~schema ~registry ?status:request_error_status ())
    ~respond_error:(Error_policy.error_responder ~registry ~body:error_body)
    ~respond_request_error:
      (Error_policy.request_error_responder ?status:request_error_status
         ~body:request_error_body)
    ()

(* The default policy is rebuilt for each endpoint so that an application that still uses
   the legacy global registration sees its statuses. A group holds [None] rather than a
   snapshot so an endpoint without its own policy picks up the default when it is
   compiled. *)
let default_policy () = policy ()
let policy_respond_error policy = policy.respond_error
