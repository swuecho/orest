(* How an API surface documents and renders errors, shared by all of its endpoints. *)

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t

type t = {
  error_responses : Response.t list;
  request_error_responses : Response.t list;
  respond_error : error_responder;
  respond_request_error : Dream.request -> Request_error.t -> Dream.response Lwt.t;
}

let documented ~schema catalogue =
  List.map
    (fun (status, description) ->
      Response.documented ~schema
        ~status:(string_of_int (Dream.status_to_int status))
        ~description ())
    catalogue

(* The common case is a JSON error body: the catalogue and the responder are derived
   from the same status mapping. A surface that answers differently, such as a health
   probe, overrides [~error_responses] (a restricted catalogue) and [~respond_error]
   (its own responder). *)
let make ?(registry = Error_policy.empty_registry) ?schema ?error_body
    ?request_error_body ?request_error_status ?error_responses ?respond_error () =
  let schema =
    match schema with
    | Some schema -> schema
    | None -> Error_policy.error_schema ~registry ()
  in
  let error_responses =
    match error_responses with
    | Some responses -> responses
    | None -> documented ~schema (Error_policy.error_catalogue ~registry ())
  in
  let request_error_responses =
    documented ~schema
      (Error_policy.request_error_catalogue ?status:request_error_status ())
  in
  let respond_error =
    match (respond_error, error_body) with
    | Some responder, _ -> responder
    | None, Some body ->
        fun request error -> Error_policy.error_responder ~registry ~body request error
    | None, None ->
        fun request error -> Error_policy.respond_error ~registry request error
  in
  let respond_request_error request error =
    match request_error_body with
    | Some body ->
        Error_policy.request_error_responder ?status:request_error_status ~body request
          error
    | None ->
        Error_policy.respond_request_error ?status:request_error_status request error
  in
  { error_responses; request_error_responses; respond_error; respond_request_error }

let respond_error policy = policy.respond_error
let respond_request_error policy = policy.respond_request_error
let error_responses policy = policy.error_responses
let request_error_responses policy = policy.request_error_responses
