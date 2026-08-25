let user_id (user : Realworld.user) = user.id

let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list request =
    let open Lwt_result.Syntax in
    let* viewer = Realworld_http.optional_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    service.list ~viewer_id:(Option.map user_id viewer) ~slug
  in
  let create body request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    service.create ~user_id:user.id ~slug body
  in
  let delete request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    let* id = Realworld_handler.int64_param_result "id" request in
    service.delete ~user_id:user.id ~slug ~id:(Comment_id.of_int64 id)
  in
  let create_body =
    Endpoint.validated_json_body ~schema:Realworld_schema.create_comment_request
      ~validate:(fun (body : Realworld_comment_dto.create_request) ->
        Realworld_comment_validation.create body.comment.body)
      Realworld_comment_dto.create_request_of_yojson
  in
  let slug =
    Endpoint.parameter ~location:`Path ~name:"slug" ~required:true
      Endpoint.string_schema
  in
  let id =
    Endpoint.parameter ~location:`Path ~name:"id" ~required:true
      Endpoint.integer_schema
  in
  let response ?status description schema encode =
    Endpoint.json_response ?status ~description ~schema encode
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  [
    Endpoint.get_json "/api/articles/:slug/comments" list ~tags:[ "Comments" ]
      ~summary:"List article comments" ~operation_id:"listComments"
      ~security:Endpoint.Optional_token ~parameters:[ slug ]
      ~response:
        (response "Comments" Realworld_schema.comment_list_response
           Realworld_comment_dto.list_response)
      ~error_responses:errors ~respond_error;
    Endpoint.post_json "/api/articles/:slug/comments" create
      ~tags:[ "Comments" ] ~summary:"Create a comment"
      ~operation_id:"createComment" ~security:Endpoint.Required_token
      ~parameters:[ slug ] ~body:create_body
      ~response:
        (response ~status:`Created "Created comment"
           Realworld_schema.comment_response Realworld_comment_dto.response)
      ~error_responses:errors ~respond_error;
    Endpoint.delete_no_content "/api/articles/:slug/comments/:id" delete
      ~tags:[ "Comments" ] ~summary:"Delete a comment"
      ~operation_id:"deleteComment" ~security:Endpoint.Required_token
      ~parameters:[ slug; id ] ~error_responses:errors ~respond_error;
  ]
