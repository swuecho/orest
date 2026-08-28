let endpoints (service : Realworld_tag_service.t) =
  let list () () _request = service.list () in
  let response =
    Endpoint.json_response ~description:"Available tags"
      ~schema:Realworld_tag_dto.response_openapi_schema Realworld_tag_dto.response
  in
  [
    Endpoint.Json.get "/api/tags" list ~tags:[ "Tags" ] ~summary:"List tags"
      ~operation_id:"listTags" ~auth:Realworld_auth.public ~request:Endpoint.no_request
      ~response ~respond_error:Realworld_http.respond_error;
  ]
