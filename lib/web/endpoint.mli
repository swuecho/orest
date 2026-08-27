(** Type-safe HTTP endpoint construction.

    Controllers should normally use {!Json} and {!No_content}. The GADT witnesses live
    under {!Internal} for advanced extensions and compile-time invariant tests. *)

type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token
type ('raw, 'validated) json_body
type 'output json_response
type t
type 'a result_lwt = ('a, App_error.t) result Lwt.t
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t

module Internal : sig
  type no_body
  type has_body
  type json_output
  type empty_output

  type _ endpoint_method =
    | Get_method : no_body endpoint_method
    | Post_method : 'body endpoint_method
    | Put_method : 'body endpoint_method
    | Patch_method : has_body endpoint_method
    | Delete_method : no_body endpoint_method

  type _ authentication =
    | Unchecked : security -> unit authentication
    | Authenticated : 'context Realworld_auth.policy -> 'context authentication

  type (_, _, _, _) operation =
    | Without_body :
        ('context -> Dream.request -> 'output result_lwt)
        -> (no_body, 'context, 'output, json_output) operation
    | With_body :
        ('raw, 'input) json_body
        * ('context -> 'input -> Dream.request -> 'output result_lwt)
        -> (has_body, 'context, 'output, json_output) operation
    | Without_body_no_content :
        ('context -> Dream.request -> unit result_lwt)
        -> (no_body, 'context, unit, empty_output) operation

  type (_, _) representation =
    | Json_output : 'output json_response -> ('output, json_output) representation
    | Empty_output : (unit, empty_output) representation

  type ('body, 'context, 'output, 'representation) specification = {
    meth : 'body endpoint_method;
    authentication : 'context authentication;
    operation : ('body, 'context, 'output, 'representation) operation;
    representation : ('output, 'representation) representation;
  }
end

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
  ?status:Dream.status ->
  description:string ->
  schema:Yojson.Safe.t ->
  ('output -> Yojson.Safe.t) ->
  'output json_response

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
  ?request_schema:Yojson.Safe.t ->
  ?responses:response list ->
  ?security:security ->
  operation_id:string ->
  summary:string ->
  string ->
  Dream.handler ->
  t

val get_json :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  (Dream.request -> 'output result_lwt) ->
  t

val get_json_with_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('request -> Dream.request -> 'output result_lwt) ->
  t

val get_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> Dream.request -> 'output result_lwt) ->
  t

val get_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> 'request -> Dream.request -> 'output result_lwt) ->
  t

val post_result_json :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  (Dream.request -> 'output result_lwt) ->
  t

val post_result_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> Dream.request -> 'output result_lwt) ->
  t

val post_result_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> 'request -> Dream.request -> 'output result_lwt) ->
  t

val post_json :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('input -> Dream.request -> 'output result_lwt) ->
  t

val post_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('context -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val post_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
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
  ('context -> 'request -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val put_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('context -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val put_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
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
  ('context -> 'request -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val patch_json :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('input -> Dream.request -> 'output result_lwt) ->
  t

val patch_json_with_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('request -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val patch_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  body:('raw, 'input) json_body ->
  response:'output json_response ->
  string ->
  ('context -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val patch_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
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
  ('context -> 'request -> 'input -> Dream.request -> 'output result_lwt) ->
  t

val delete_json_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> Dream.request -> 'output result_lwt) ->
  t

val delete_json_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  response:'output json_response ->
  string ->
  ('context -> 'request -> Dream.request -> 'output result_lwt) ->
  t

val delete_no_content :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  summary:string ->
  operation_id:string ->
  string ->
  (Dream.request -> unit result_lwt) ->
  t

val delete_no_content_with_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?security:security ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  string ->
  ('request -> Dream.request -> unit result_lwt) ->
  t

val delete_no_content_with_auth :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  summary:string ->
  operation_id:string ->
  string ->
  ('context -> Dream.request -> unit result_lwt) ->
  t

val delete_no_content_with_auth_request :
  ?tags:string list ->
  ?parameters:parameter list ->
  ?error_responses:response list ->
  ?respond_error:error_responder ->
  auth:'context Realworld_auth.policy ->
  request:'request Request_decoder.t ->
  summary:string ->
  operation_id:string ->
  string ->
  ('context -> 'request -> Dream.request -> unit result_lwt) ->
  t

module Json : module type of struct
  let get = get_json
  let get_with_request = get_json_with_request
  let get_with_auth = get_json_with_auth
  let get_with_auth_request = get_json_with_auth_request
  let post = post_json
  let post_with_auth = post_json_with_auth
  let post_with_auth_request = post_json_with_auth_request
  let post_result = post_result_json
  let post_result_with_auth = post_result_json_with_auth
  let post_result_with_auth_request = post_result_json_with_auth_request
  let put_with_auth = put_json_with_auth
  let put_with_auth_request = put_json_with_auth_request
  let patch = patch_json
  let patch_with_request = patch_json_with_request
  let patch_with_auth = patch_json_with_auth
  let patch_with_auth_request = patch_json_with_auth_request
  let delete_with_auth = delete_json_with_auth
  let delete_with_auth_request = delete_json_with_auth_request
end

module No_content : module type of struct
  let delete = delete_no_content
  let delete_with_request = delete_no_content_with_request
  let delete_with_auth = delete_no_content_with_auth
  let delete_with_auth_request = delete_no_content_with_auth_request
end

val dream_route : t -> Dream.route
val dream_routes : t list -> Dream.route list
val contract : t -> Api_contract.operation
val contracts : t list -> Api_contract.operation list
val handler : t -> Dream.handler
