let comment_id = Route.param ~name:"id" Parameter.Codec.(map Comment_id.of_int64 int64)

let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list slug context =
    let viewer = Handler_context.auth context in
    service.list ~viewer_id:(Realworld_endpoint.optional_user_id viewer) ~slug
  in
  let create slug context =
    let authenticated = Handler_context.auth context in
    let body = Handler_context.body context in
    service.create ~user_id:(Realworld_endpoint.user_id authenticated) ~slug body
  in
  let delete slug id context =
    let authenticated = Handler_context.auth context in
    service.delete ~user_id:(Realworld_endpoint.user_id authenticated) ~slug ~id
  in
  let response ?status description codec =
    Endpoint.json_response ?status ~description codec
  in
  let policy = Realworld_endpoint.policy in
  let comments =
    Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "comments")
  in
  [
    Endpoint.Json.get comments list ~tags:[ "Comments" ]
      ~summary:"List article comments" ~operation_id:"listComments"
      ~auth:(Realworld_endpoint.optional authenticate)
      ~request:Endpoint.no_request
      ~response:(response "Comments" Realworld_comment_dto.list_response_codec)
      ~policy;
    Endpoint.Json.post
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "comments")
      create ~tags:[ "Comments" ] ~summary:"Create a comment"
      ~operation_id:"createComment"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request ~body:Realworld_comment_endpoint.create_body
      ~response:
        (response ~status:`Created "Created comment"
           Realworld_comment_dto.response_codec)
      ~policy;
    Endpoint.No_content.delete
      Route.(
        root / "api" / "articles" /: Realworld_endpoint.slug / "comments" /: comment_id)
      delete ~tags:[ "Comments" ] ~summary:"Delete a comment"
      ~operation_id:"deleteComment"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request ~policy;
  ]
