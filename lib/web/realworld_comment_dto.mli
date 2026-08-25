type create = private { body : string }
type create_request = private { comment : create }

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val validate_create :
  create_request -> Realworld_comment_validation.create Validation.t
val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld.comment -> Yojson.Safe.t
val list_response : Realworld.comment list -> Yojson.Safe.t
