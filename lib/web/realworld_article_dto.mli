type create_request
type update_request

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val create_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val validate_create :
  create_request -> Realworld_article_validation.create Validation.t
val validate_update :
  update_request -> Realworld_article_validation.update Validation.t
val create_body :
  (create_request, Realworld_article_validation.create) Endpoint.json_body
val update_body :
  (update_request, Realworld_article_validation.update) Endpoint.json_body
val response_openapi_schema : Yojson.Safe.t
val list_response_openapi_schema : Yojson.Safe.t
val response : Realworld.article -> Yojson.Safe.t
val list_response : Realworld.article list -> int64 -> Yojson.Safe.t
