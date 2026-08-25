let login_body =
  Endpoint.validated_json_body
    ~schema:Realworld_user_dto.login_request_openapi_schema
    ~validate:Realworld_user_dto.validate_login
    Realworld_user_dto.login_request_of_yojson

let registration_body =
  Endpoint.validated_json_body
    ~schema:Realworld_user_dto.registration_request_openapi_schema
    ~validate:Realworld_user_dto.validate_registration
    Realworld_user_dto.registration_request_of_yojson

let update_body =
  Endpoint.validated_json_body
    ~schema:Realworld_user_dto.update_request_openapi_schema
    ~validate:Realworld_user_dto.validate_update
    Realworld_user_dto.update_request_of_yojson
