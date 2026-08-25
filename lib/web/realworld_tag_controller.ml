let endpoints (service : Realworld_tag_service.t) =
  let list _request = service.list () in
  let response =
    Endpoint.json_response ~description:"Available tags"
      ~schema:Realworld_schema.tag_list_response Realworld_tag_dto.response
  in
  [
    Endpoint.get_json "/api/tags" list ~tags:[ "Tags" ] ~summary:"List tags"
      ~operation_id:"listTags" ~response
      ~respond_error:Realworld_http.respond_error;
  ]
