(* How an API surface documents and renders errors, shared by all of its endpoints. One
   constructor covers the common JSON case and the probe/custom case; the {!Internal}
   submodule exposes the representation the compiler reads. *)

open Response
open Endpoint_types

type t = {
  error_responses : Response.t list;
  request_error_responses : Response.t list;
  respond_error : error_responder;
  respond_request_error : request_error_responder;
}

let documented_responses ?schema catalogue =
  List.map
    (fun (status, description) ->
      documented ?schema
        ~status:(string_of_int (Dream.status_to_int status))
        ~description ())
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

(* One constructor for every surface. The common case is a JSON error body: pass
   [~error_body]/[~request_error_body] and the framework derives the catalogue and the
   responder. A surface that answers differently, such as a health probe, overrides
   [~error_responses] (a restricted catalogue) or [~respond_error] (its own responder).
   With neither, the framework's default JSON responder is used. *)
let make ?request_error_status ?(registry = Error_policy.empty_registry) ?schema
    ?error_responses:error_responses_arg
    ?request_error_responses:request_error_responses_arg ?respond_error
    ?respond_request_error ?error_body ?request_error_body () =
  let schema =
    match schema with
    | Some schema -> schema
    | None -> Error_policy.error_schema_for ~registry ()
  in
  let error_responses =
    match error_responses_arg with
    | Some responses -> responses
    | None -> error_responses ~schema ~registry ()
  in
  let request_error_responses =
    match request_error_responses_arg with
    | Some responses -> responses
    | None -> request_error_responses ~schema ~registry ?status:request_error_status ()
  in
  let respond_error =
    match (respond_error, error_body) with
    | Some responder, _ -> responder
    | None, Some body ->
        fun request error -> Error_policy.error_responder ~registry ~body request error
    | None, None -> fun request error -> Error_policy.respond_error request error
  in
  let respond_request_error =
    match (respond_request_error, request_error_body) with
    | Some responder, _ -> responder
    | None, Some body ->
        fun request error ->
          Error_policy.request_error_responder ?status:request_error_status ~body
            request error
    | None, None ->
        fun request error -> Error_policy.respond_request_error request error
  in
  { error_responses; request_error_responses; respond_error; respond_request_error }

(* The default policy is rebuilt for each endpoint so that an application that still uses
   the legacy global registration sees its statuses. A group holds [None] rather than a
   snapshot so an endpoint without its own policy picks up the default when it is
   compiled. *)
let default () = make ()
let respond_error policy = policy.respond_error
let catalogue policy = policy.error_responses
let request_catalogue policy = policy.request_error_responses
let respond_request_error policy = policy.respond_request_error

module Internal = struct
  let default = default
  let respond_error = respond_error
  let catalogue = catalogue
  let request_catalogue = request_catalogue
  let respond_request_error = respond_request_error
end
