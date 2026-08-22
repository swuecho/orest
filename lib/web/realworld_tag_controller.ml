module Endpoint = Realworld_endpoint

let routes (service : Realworld_tag_service.t) =
  let list request =
    Endpoint.respond request Realworld_dto.tags_response (service.list ())
  in
  [ Dream.get "/api/tags" list ]
