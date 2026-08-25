type create_request
type update_request

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val validate_create : create_request -> Realworld_article_command.create Validation.t
val validate_update : update_request -> Realworld_article_command.update Validation.t

val validate_pagination :
  limit:string option -> offset:string option -> (int32 * int32) Validation.t

val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld.article -> Yojson.Safe.t
val list_response : Realworld.article list -> int64 -> Yojson.Safe.t
