module Handler = Realworld_handler

let user_id (user : Realworld.user) = user.id

let endpoints ~authenticate (service : Realworld_comment_service.t) =
  let list request =
    let open Lwt_result.Syntax in
    (let* viewer = Realworld_http.optional_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     service.list ~viewer_id:(Option.map user_id viewer) ~slug)
    |> Handler.respond request Realworld_comment_dto.list_response
  in
  let create request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     let* body =
       Http.decode_body Realworld_comment_dto.create_request_of_yojson request
     in
     let* comment =
       Handler.validate_result
         (Realworld_comment_validation.create body.comment.body)
     in
     service.create ~user_id:user.id ~slug comment)
    |> Handler.respond request ~status:`Created Realworld_comment_dto.response
  in
  let delete request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     let* id = Handler.int64_param_result "id" request in
     service.delete ~user_id:user.id ~slug ~id:(Comment_id.of_int64 id))
    |> Handler.no_content request
  in
  let slug =
    Endpoint.parameter ~location:`Path ~name:"slug" ~required:true
      Endpoint.string_schema
  in
  let id =
    Endpoint.parameter ~location:`Path ~name:"id" ~required:true
      Endpoint.integer_schema
  in
  let response status description schema =
    Endpoint.response ~status ~description ~schema ()
  in
  let errors = Endpoint.standard_error_responses in
  [
    Endpoint.get "/api/articles/:slug/comments" list ~tags:[ "Comments" ]
      ~summary:"List article comments" ~operation_id:"listComments"
      ~security:Endpoint.Optional_token ~parameters:[ slug ]
      ~responses:
        (response "200" "Comments" Realworld_schema.comment_list_response
        :: errors);
    Endpoint.post "/api/articles/:slug/comments" create ~tags:[ "Comments" ]
      ~summary:"Create a comment" ~operation_id:"createComment"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~request_schema:Realworld_schema.create_comment_request
      ~responses:
        (response "201" "Created comment" Realworld_schema.comment_response
        :: errors);
    Endpoint.delete "/api/articles/:slug/comments/:id" delete
      ~tags:[ "Comments" ] ~summary:"Delete a comment"
      ~operation_id:"deleteComment" ~security:Endpoint.Required_token
      ~parameters:[ slug; id ]
      ~responses:
        (Endpoint.response ~status:"204" ~description:"Comment deleted" ()
        :: errors);
  ]
