let slug_request =
  Parameter.path ~name:"slug"
    (Parameter.Codec.make ~schema:Endpoint.string_schema Slug.parse)
  |> Request_decoder.parameter

let comment_id_request =
  Parameter.path ~name:"id" Parameter.Codec.int64
  |> Request_decoder.parameter
  |> Request_decoder.map Comment_id.of_int64

let delete_request =
  let open Request_decoder.Syntax in
  let+ slug = slug_request and+ id = comment_id_request in
  (slug, id)

let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list context =
    let viewer = Handler_context.auth context in
    let slug = Handler_context.params context in
    service.list ~viewer_id:(Realworld_endpoint.optional_user_id viewer) ~slug
  in
  let create context =
    let authenticated = Handler_context.auth context in
    let slug = Handler_context.params context in
    let body = Handler_context.body context in
    service.create ~user_id:(Realworld_endpoint.user_id authenticated) ~slug body
  in
  let delete context =
    let authenticated = Handler_context.auth context in
    let slug, id = Handler_context.params context in
    service.delete ~user_id:(Realworld_endpoint.user_id authenticated) ~slug ~id
  in
  let response ?status description codec =
    Endpoint.json_response ?status ~description codec
  in
  let policy = Realworld_endpoint.policy in
  [
    Endpoint.Json.get "/api/articles/:slug/comments" list ~tags:[ "Comments" ]
      ~summary:"List article comments" ~operation_id:"listComments"
      ~auth:(Realworld_endpoint.optional authenticate)
      ~request:slug_request
      ~response:(response "Comments" Realworld_comment_dto.list_response_codec)
      ~policy;
    Endpoint.Json.post "/api/articles/:slug/comments" create ~tags:[ "Comments" ]
      ~summary:"Create a comment" ~operation_id:"createComment"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:slug_request ~body:Realworld_comment_endpoint.create_body
      ~response:
        (response ~status:`Created "Created comment"
           Realworld_comment_dto.response_codec)
      ~policy;
    Endpoint.No_content.delete "/api/articles/:slug/comments/:id" delete
      ~tags:[ "Comments" ] ~summary:"Delete a comment" ~operation_id:"deleteComment"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:delete_request ~policy;
  ]
