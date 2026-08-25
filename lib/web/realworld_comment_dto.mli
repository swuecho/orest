type create_request

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val validate_create :
  create_request -> Realworld_comment_validation.create Validation.t
val create_body :
  (create_request, Realworld_comment_validation.create) Endpoint.json_body
val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld.comment -> Yojson.Safe.t
val list_response : Realworld.comment list -> Yojson.Safe.t
