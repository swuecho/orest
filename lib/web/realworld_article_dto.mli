type create_request
type update_request

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val validate_create : create_request -> Realworld.new_article Validation.t
val validate_update : update_request -> Realworld.article_update Validation.t

val validate_pagination :
  limit:string option -> offset:string option -> (int32 * int32) Validation.t

val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld_article_view.t -> Yojson.Safe.t
val list_response : Realworld_article_view.t list -> int64 -> Yojson.Safe.t
