let create_body =
  Endpoint.validated_json_body
    ~schema:Realworld_article_dto.create_request_openapi_schema
    ~validate:Realworld_article_dto.validate_create
    Realworld_article_dto.create_request_of_yojson

let update_body =
  Endpoint.validated_json_body
    ~schema:Realworld_article_dto.update_request_openapi_schema
    ~validate:Realworld_article_dto.validate_update
    Realworld_article_dto.update_request_of_yojson
