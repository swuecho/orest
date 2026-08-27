type create_request

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val validate_create : create_request -> Comment_body.t Validation.t
val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld_comment_view.t -> Yojson.Safe.t
val list_response : Realworld_comment_view.t list -> Yojson.Safe.t
