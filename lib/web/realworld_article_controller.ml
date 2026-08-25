let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_article_validation.pagination
    ~limit:(Dream.query request "limit")
    ~offset:(Dream.query request "offset")

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let create_body =
    Endpoint.validated_json_body
      ~schema:Realworld_article_dto.create_request_openapi_schema
      ~validate:Realworld_article_dto.validate_create
      Realworld_article_dto.create_request_of_yojson
  in
  let update_body =
    Endpoint.validated_json_body
      ~schema:Realworld_article_dto.update_request_openapi_schema
      ~validate:Realworld_article_dto.validate_update
      Realworld_article_dto.update_request_of_yojson
  in
  let list request =
    let open Lwt_result.Syntax in
    let* viewer = Realworld_http.optional_user authenticate request in
    let* limit, offset =
      Realworld_handler.validate_result (pagination request)
    in
    let filters : Realworld.article_filters =
      {
        tag = Dream.query request "tag";
        author = Dream.query request "author";
        favorited_by = Dream.query request "favorited";
        limit;
        offset;
      }
    in
    service.list ~viewer_id:(Option.map user_id viewer) filters
  in
  let feed request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* limit, offset =
      Realworld_handler.validate_result (pagination request)
    in
    service.feed ~viewer_id:user.id ~limit ~offset
  in
  let create command request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    service.create ~author_id:user.id command
  in
  let get request =
    let open Lwt_result.Syntax in
    let* viewer = Realworld_http.optional_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    service.get ~viewer_id:(Option.map user_id viewer) slug
  in
  let update command request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    service.update ~user_id:user.id ~slug command
  in
  let delete request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    service.delete ~user_id:user.id ~slug
  in
  let change_favorite favorite request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* slug = Realworld_handler.param_result "slug" Slug.parse request in
    let operation = if favorite then service.favorite else service.unfavorite in
    operation ~user_id:user.id ~slug
  in
  let query name description =
    Endpoint.parameter ~location:`Query ~name ~description
      Endpoint.string_schema
  in
  let pagination_parameters =
    [
      query "limit" "Maximum number of articles (1-100)";
      query "offset" "Number of articles to skip";
    ]
  in
  let list_parameters =
    [
      query "tag" "Filter by tag";
      query "author" "Filter by author username";
      query "favorited" "Filter by favoriting username";
    ]
    @ pagination_parameters
  in
  let slug =
    Endpoint.parameter ~location:`Path ~name:"slug" ~required:true
      Endpoint.string_schema
  in
  let article_response ?status description =
    Endpoint.json_response ?status ~description
      ~schema:Realworld_article_dto.response_openapi_schema
      Realworld_article_dto.response
  in
  let article_list_response description =
    Endpoint.json_response ~description
      ~schema:Realworld_article_dto.list_response_openapi_schema (fun (articles, count) ->
        Realworld_article_dto.list_response articles count)
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  [
    Endpoint.get_json "/api/articles/feed" feed ~tags:[ "Articles" ]
      ~summary:"Get the current user's feed" ~operation_id:"getArticleFeed"
      ~security:Endpoint.Required_token ~parameters:pagination_parameters
      ~response:(article_list_response "Article feed")
      ~error_responses:errors ~respond_error;
    Endpoint.get_json "/api/articles" list ~tags:[ "Articles" ]
      ~summary:"List articles" ~operation_id:"listArticles"
      ~security:Endpoint.Optional_token ~parameters:list_parameters
      ~response:(article_list_response "Articles")
      ~error_responses:errors ~respond_error;
    Endpoint.post_json "/api/articles" create ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle"
      ~security:Endpoint.Required_token ~body:create_body
      ~response:(article_response ~status:`Created "Created article")
      ~error_responses:errors ~respond_error;
    Endpoint.get_json "/api/articles/:slug" get ~tags:[ "Articles" ]
      ~summary:"Get an article" ~operation_id:"getArticle"
      ~security:Endpoint.Optional_token ~parameters:[ slug ]
      ~response:(article_response "Article")
      ~error_responses:errors ~respond_error;
    Endpoint.put_json "/api/articles/:slug" update ~tags:[ "Articles" ]
      ~summary:"Update an article" ~operation_id:"updateArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~body:update_body
      ~response:(article_response "Updated article")
      ~error_responses:errors ~respond_error;
    Endpoint.delete_no_content "/api/articles/:slug" delete ~tags:[ "Articles" ]
      ~summary:"Delete an article" ~operation_id:"deleteArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~error_responses:errors ~respond_error;
    Endpoint.post_result_json "/api/articles/:slug/favorite"
      (change_favorite true) ~tags:[ "Favorites" ]
      ~summary:"Favorite an article" ~operation_id:"favoriteArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~response:(article_response "Favorited article")
      ~error_responses:errors ~respond_error;
    Endpoint.delete_json "/api/articles/:slug/favorite" (change_favorite false)
      ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle" ~security:Endpoint.Required_token
      ~parameters:[ slug ]
      ~response:(article_response "Unfavorited article")
      ~error_responses:errors ~respond_error;
  ]
