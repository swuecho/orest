let endpoints (service : Realworld_tag_service.t) =
  let list _context = service.list () in
  let response =
    Endpoint.json_response ~description:"Available tags"
      Realworld_tag_dto.response_codec
  in
  let policy = Realworld_endpoint.policy in
  [
    Endpoint.Json.get
      Route.(root / "api" / "tags")
      list ~tags:[ "Tags" ] ~summary:"List tags" ~operation_id:"listTags"
      ~auth:Realworld_endpoint.public ~request:Endpoint.no_request ~response ~policy;
  ]
