let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list viewer request =
    let open Lwt_result.Syntax in
    let* slug = Realworld_http.path "slug" Slug.parse request in
    service.list ~viewer_id:(Realworld_auth.optional_user_id viewer) ~slug
  in
  let create authenticated body request =
    let open Lwt_result.Syntax in
    let* slug = Realworld_http.path "slug" Slug.parse request in
    service.create ~user_id:(Realworld_auth.user_id authenticated) ~slug body
  in
  let delete authenticated request =
    let open Lwt_result.Syntax in
    let* slug = Realworld_http.path "slug" Slug.parse request in
    let* id = Realworld_http.int64_path "id" request in
    service.delete
      ~user_id:(Realworld_auth.user_id authenticated)
      ~slug ~id:(Comment_id.of_int64 id)
  in
  let slug =
    Endpoint.parameter ~location:`Path ~name:"slug" ~required:true
      Endpoint.string_schema
  in
  let id =
    Endpoint.parameter ~location:`Path ~name:"id" ~required:true Endpoint.integer_schema
  in
  let response ?status description schema encode =
    Endpoint.json_response ?status ~description ~schema encode
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  let respond_request_error = Realworld_http.respond_request_error in
  [
    Endpoint.get_json_with_auth "/api/articles/:slug/comments" list ~tags:[ "Comments" ]
      ~summary:"List article comments" ~operation_id:"listComments"
      ~auth:(Realworld_auth.optional authenticate)
      ~parameters:[ slug ]
      ~response:
        (response "Comments" Realworld_comment_dto.list_response_openapi_schema
           Realworld_comment_dto.list_response)
      ~error_responses:errors ~respond_error;
    Endpoint.post_json_with_auth "/api/articles/:slug/comments" create
      ~tags:[ "Comments" ] ~summary:"Create a comment" ~operation_id:"createComment"
      ~auth:(Realworld_auth.required authenticate)
      ~parameters:[ slug ] ~body:Realworld_comment_endpoint.create_body
      ~response:
        (response ~status:`Created "Created comment"
           Realworld_comment_dto.response_openapi_schema Realworld_comment_dto.response)
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.delete_no_content_with_auth "/api/articles/:slug/comments/:id" delete
      ~tags:[ "Comments" ] ~summary:"Delete a comment" ~operation_id:"deleteComment"
      ~auth:(Realworld_auth.required authenticate)
      ~parameters:[ slug; id ] ~error_responses:errors ~respond_error;
  ]
