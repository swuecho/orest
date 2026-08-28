(** Type-safe HTTP endpoint construction. *)

type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token
type json_status = [ `OK | `Created | `Accepted ]
type ('raw, 'validated) json_body
type 'output json_response
type t
type 'a result_lwt = ('a, App_error.t) result Lwt.t
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t

type ('context, 'request, 'output) handler =
  'context -> 'request -> Dream.request -> 'output result_lwt

type ('context, 'request, 'input, 'output) body_handler =
  'context -> 'request -> 'input -> Dream.request -> 'output result_lwt

val string_schema : Yojson.Safe.t
val integer_schema : Yojson.Safe.t

val parameter :
  ?description:string ->
  ?required:bool ->
  location:parameter_location ->
  name:string ->
  Yojson.Safe.t ->
  parameter

val response :
  ?schema:Yojson.Safe.t -> status:string -> description:string -> unit -> response

val standard_error_responses : response list

val json_body :
  schema:Yojson.Safe.t ->
  (Yojson.Safe.t -> ('raw, string) result) ->
  ('raw, 'raw) json_body

val validated_json_body :
  schema:Yojson.Safe.t ->
  validate:('raw -> 'validated Validation.t) ->
  (Yojson.Safe.t -> ('raw, string) result) ->
  ('raw, 'validated) json_body

val json_response :
  ?status:json_status ->
  description:string ->
  schema:Yojson.Safe.t ->
  ('output -> Yojson.Safe.t) ->
  'output json_response

val no_request : unit Request_decoder.t

module Json : sig
  val get :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'output) handler ->
    t

  val post_result :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'output) handler ->
    t

  val post :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    ?respond_request_error:request_error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'input, 'output) body_handler ->
    t

  val put :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    ?respond_request_error:request_error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'input, 'output) body_handler ->
    t

  val patch :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    ?respond_request_error:request_error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'input, 'output) body_handler ->
    t

  val delete :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'request, 'output) handler ->
    t
end

module No_content : sig
  val delete :
    ?tags:string list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    string ->
    ('context, 'request, unit) handler ->
    t
end

(** Explicit escape hatch for endpoints whose response pipeline is not represented by
    the typed JSON and no-content builders. *)
module Raw : sig
  val make :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?request_schema:Yojson.Safe.t ->
    ?responses:response list ->
    ?security:security ->
    meth:http_method ->
    operation_id:string ->
    summary:string ->
    string ->
    Dream.handler ->
    t

  val get :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?responses:response list ->
    operation_id:string ->
    summary:string ->
    string ->
    Dream.handler ->
    t
end

val dream_route : t -> Dream.route
val dream_routes : t list -> Dream.route list
val contract : t -> Api_contract.operation
val contracts : t list -> Api_contract.operation list
val handler : t -> Dream.handler
