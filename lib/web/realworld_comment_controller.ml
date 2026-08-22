module Endpoint = Realworld_endpoint

let user_id (user : Realworld.user) = user.id

let routes ~authenticate (service : Realworld_comment_service.t) =
  let list =
    Endpoint.optional_user authenticate
    @@ fun viewer request ->
    Endpoint.respond request Realworld_dto.comments_response
      (service.list ~viewer_id:(Option.map user_id viewer)
         ~slug:(Dream.param request "slug"))
  in
  let create =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.decode Realworld_dto.new_comment_request_of_yojson
    @@ fun body ->
    Endpoint.validate (Realworld_validation.comment_body body.comment.body)
    @@ fun comment request ->
    Endpoint.respond request ~status:`Created Realworld_dto.comment_response
      (service.create ~user_id:user.id ~slug:(Dream.param request "slug") comment)
  in
  let delete =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.int64_param "id"
    @@ fun id request ->
    Endpoint.no_content request
      (service.delete ~user_id:user.id ~slug:(Dream.param request "slug") ~id)
  in
  [ Dream.get "/api/articles/:slug/comments" list;
    Dream.post "/api/articles/:slug/comments" create;
    Dream.delete "/api/articles/:slug/comments/:id" delete ]
