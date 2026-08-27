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
type 'error operation_error_responder =
  Dream.request -> 'error -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type 'output handler = Dream.request -> 'output result_lwt

type ('request, 'output) request_handler =
  'request -> Dream.request -> 'output result_lwt

type ('context, 'output) authenticated_handler =
  'context -> Dream.request -> 'output result_lwt

type ('context, 'request, 'output) authenticated_request_handler =
  'context -> 'request -> Dream.request -> 'output result_lwt

type ('input, 'output) body_handler = 'input -> Dream.request -> 'output result_lwt

type ('request, 'input, 'output) request_body_handler =
  'request -> 'input -> Dream.request -> 'output result_lwt

type ('context, 'input, 'output) authenticated_body_handler =
  'context -> 'input -> Dream.request -> 'output result_lwt

type ('context, 'request, 'input, 'output) authenticated_request_body_handler =
  'context -> 'request -> 'input -> Dream.request -> 'output result_lwt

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

  type (_, _, _, _, _) operation =
    | Without_body :
        'request Request_decoder.t
        * ('context -> 'request -> Dream.request -> ('output, 'error) result Lwt.t)
        -> (no_body, 'context, 'output, json_output, 'error) operation
    | With_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * ('context ->
          'request ->
          'input ->
          Dream.request ->
          ('output, 'error) result Lwt.t)
        -> (has_body, 'context, 'output, json_output, 'error) operation
    | Without_body_no_content :
        'request Request_decoder.t
        * ('context -> 'request -> Dream.request -> (unit, 'error) result Lwt.t)
        -> (no_body, 'context, unit, empty_output, 'error) operation

  type (_, _) representation =
    | Json_output : 'output json_response -> ('output, json_output) representation
    | Empty_output : (unit, empty_output) representation

  type ('body, 'context, 'output, 'representation, 'error) specification = {
    meth : 'body endpoint_method;
    authentication : 'context authentication;
    operation : ('body, 'context, 'output, 'representation, 'error) operation;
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

module Json : sig
  val get :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?security:security ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    'output handler ->
    t

  val get_with_request :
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
    ('request, 'output) request_handler ->
    t

  val get_with_auth :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'output) authenticated_handler ->
    t

  val get_with_auth_request :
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
    ('context, 'request, 'output) authenticated_request_handler ->
    t

  val post_result :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?security:security ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    'output handler ->
    t

  val post_result_with_auth :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'output) authenticated_handler ->
    t

  val post_result_with_auth_request :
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
    ('context, 'request, 'output) authenticated_request_handler ->
    t

  val post :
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
    ('input, 'output) body_handler ->
    t

  val post_with_auth :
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
    ('context, 'input, 'output) authenticated_body_handler ->
    t

  val post_with_auth_request :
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
    ('context, 'request, 'input, 'output) authenticated_request_body_handler ->
    t

  val put_with_auth :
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
    ('context, 'input, 'output) authenticated_body_handler ->
    t

  val put_with_auth_request :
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
    ('context, 'request, 'input, 'output) authenticated_request_body_handler ->
    t

  val patch :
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
    ('input, 'output) body_handler ->
    t

  val patch_with_request :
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
    ('request, 'input, 'output) request_body_handler ->
    t

  val patch_with_auth :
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
    ('context, 'input, 'output) authenticated_body_handler ->
    t

  val patch_with_auth_request :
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
    ('context, 'request, 'input, 'output) authenticated_request_body_handler ->
    t

  val delete_with_auth :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    string ->
    ('context, 'output) authenticated_handler ->
    t

  val delete_with_auth_request :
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
    ('context, 'request, 'output) authenticated_request_handler ->
    t
end

module No_content : sig
  val delete :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?security:security ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    summary:string ->
    operation_id:string ->
    string ->
    unit handler ->
    t

  val delete_with_request :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?security:security ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    string ->
    ('request, unit) request_handler ->
    t

  val delete_with_auth :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    summary:string ->
    operation_id:string ->
    string ->
    ('context, unit) authenticated_handler ->
    t

  val delete_with_auth_request :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?error_responses:response list ->
    ?respond_error:error_responder ->
    auth:'context Realworld_auth.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    string ->
    ('context, 'request, unit) authenticated_request_handler ->
    t
end

module Application : sig
  module Json : sig
    val post_with_auth :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output json_response ->
      string ->
      ('context ->
      'input ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t

    val get_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      response:'output json_response ->
      string ->
      ('context ->
      'request ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t

    val post_result_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      response:'output json_response ->
      string ->
      ('context ->
      'request ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t

    val delete_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      response:'output json_response ->
      string ->
      ('context ->
      'request ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t

    val post_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output json_response ->
      string ->
      ('context ->
      'request ->
      'input ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t

    val put_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output json_response ->
      string ->
      ('context ->
      'request ->
      'input ->
      Dream.request ->
      ('output, Use_case_error.t) result Lwt.t) ->
      t
  end

  module No_content : sig
    val delete_with_auth_request :
      ?tags:string list ->
      ?parameters:parameter list ->
      ?error_responses:response list ->
      auth:'context Realworld_auth.policy ->
      request:'request Request_decoder.t ->
      summary:string ->
      operation_id:string ->
      string ->
      ('context ->
      'request ->
      Dream.request ->
      (unit, Use_case_error.t) result Lwt.t) ->
      t
  end
end

val dream_route : t -> Dream.route
val dream_routes : t list -> Dream.route list
val contract : t -> Api_contract.operation
val contracts : t list -> Api_contract.operation list
val handler : t -> Dream.handler
