let create_body =
  Endpoint.validated_json_body
    ~schema:Realworld_comment_dto.create_request_openapi_schema
    ~validate:Realworld_comment_dto.validate_create
    Realworld_comment_dto.create_request_of_yojson
