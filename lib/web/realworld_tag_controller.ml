module Handler = Realworld_handler

let endpoints (service : Realworld_tag_service.t) =
  let list request =
    Handler.respond request Realworld_tag_dto.response (service.list ())
  in
  [ Endpoint.get "/api/tags" list ~tags:[ "Tags" ]
      ~summary:"List tags" ~operation_id:"listTags"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Available tags"
            ~schema:Realworld_schema.tag_list_response () ] ]
