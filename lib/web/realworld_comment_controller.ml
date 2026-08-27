let slug_request =
  Request_decoder.path ~name:"slug" ~schema:Endpoint.string_schema Slug.parse

let comment_id_request =
  let open Request_decoder.Syntax in
  let+ id =
    Request_decoder.path ~name:"id" ~schema:Endpoint.integer_schema (fun value ->
        match Int64.of_string_opt value with
        | Some id -> Ok id
        | None -> Error "is invalid")
  in
  Comment_id.of_int64 id

let delete_request =
  let open Request_decoder.Syntax in
  let+ slug = slug_request and+ id = comment_id_request in
  (slug, id)

let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list viewer slug _request =
    service.list ~viewer_id:(Realworld_auth.optional_user_id viewer) ~slug
  in
  let create authenticated slug body _request =
    service.create ~user_id:(Realworld_auth.user_id authenticated) ~slug body
  in
  let delete authenticated (slug, id) _request =
    service.delete ~user_id:(Realworld_auth.user_id authenticated) ~slug ~id
  in
  let response ?status description schema encode =
    Endpoint.json_response ?status ~description ~schema encode
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  let respond_request_error = Realworld_http.respond_request_error in
  [
    Endpoint.Json.get_with_auth_request "/api/articles/:slug/comments" list
      ~tags:[ "Comments" ] ~summary:"List article comments" ~operation_id:"listComments"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:slug_request
      ~response:
        (response "Comments" Realworld_comment_dto.list_response_openapi_schema
           Realworld_comment_dto.list_response)
      ~error_responses:errors ~respond_error;
    Endpoint.Json.post_with_auth_request "/api/articles/:slug/comments" create
      ~tags:[ "Comments" ] ~summary:"Create a comment" ~operation_id:"createComment"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request ~body:Realworld_comment_endpoint.create_body
      ~response:
        (response ~status:`Created "Created comment"
           Realworld_comment_dto.response_openapi_schema Realworld_comment_dto.response)
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.No_content.delete_with_auth_request "/api/articles/:slug/comments/:id"
      delete ~tags:[ "Comments" ] ~summary:"Delete a comment"
      ~operation_id:"deleteComment"
      ~auth:(Realworld_auth.required authenticate)
      ~request:delete_request ~error_responses:errors ~respond_error;
  ]
