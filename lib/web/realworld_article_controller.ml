module Handler = Realworld_handler

let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_article_validation.pagination
    ~limit:(Dream.query request "limit")
    ~offset:(Dream.query request "offset")

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let list request =
    let open Lwt_result.Syntax in
    (let* viewer = Realworld_http.optional_user authenticate request in
     let* limit, offset = Handler.validate_result (pagination request) in
     let filters : Realworld.article_filters =
       {
         tag = Dream.query request "tag";
         author = Dream.query request "author";
         favorited_by = Dream.query request "favorited";
         limit;
         offset;
       }
     in
     service.list ~viewer_id:(Option.map user_id viewer) filters)
    |> Handler.respond request (fun (articles, count) ->
        Realworld_article_dto.list_response articles count)
  in
  let feed request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* limit, offset = Handler.validate_result (pagination request) in
     service.feed ~viewer_id:user.id ~limit ~offset)
    |> Handler.respond request (fun (articles, count) ->
        Realworld_article_dto.list_response articles count)
  in
  let create request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* command =
       Handler.decode_and_validate_body Realworld_article_input.create.decode
         Realworld_article_input.create.validate request
     in
     service.create ~author_id:user.id command)
    |> Handler.respond request ~status:`Created Realworld_article_dto.response
  in
  let get request =
    let open Lwt_result.Syntax in
    (let* viewer = Realworld_http.optional_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     service.get ~viewer_id:(Option.map user_id viewer) slug)
    |> Handler.respond request Realworld_article_dto.response
  in
  let update request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     let* command =
       Handler.decode_and_validate_body Realworld_article_input.update.decode
         Realworld_article_input.update.validate request
     in
     service.update ~user_id:user.id ~slug command)
    |> Handler.respond request Realworld_article_dto.response
  in
  let delete request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     service.delete ~user_id:user.id ~slug)
    |> Handler.no_content request
  in
  let change_favorite favorite request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user authenticate request in
     let* slug = Handler.param_result "slug" Slug.parse request in
     let operation =
       if favorite then service.favorite else service.unfavorite
     in
     operation ~user_id:user.id ~slug)
    |> Handler.respond request Realworld_article_dto.response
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
  let response status description schema =
    Endpoint.response ~status ~description ~schema ()
  in
  let errors = Endpoint.standard_error_responses in
  [
    Endpoint.get "/api/articles/feed" feed ~tags:[ "Articles" ]
      ~summary:"Get the current user's feed" ~operation_id:"getArticleFeed"
      ~security:Endpoint.Required_token ~parameters:pagination_parameters
      ~responses:
        (response "200" "Article feed" Realworld_schema.article_list_response
        :: errors);
    Endpoint.get "/api/articles" list ~tags:[ "Articles" ]
      ~summary:"List articles" ~operation_id:"listArticles"
      ~security:Endpoint.Optional_token ~parameters:list_parameters
      ~responses:
        (response "200" "Articles" Realworld_schema.article_list_response
        :: errors);
    Endpoint.post_with_body "/api/articles" create ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle"
      ~security:Endpoint.Required_token ~body:Realworld_article_input.create
      ~responses:
        (response "201" "Created article" Realworld_schema.article_response
        :: errors);
    Endpoint.get "/api/articles/:slug" get ~tags:[ "Articles" ]
      ~summary:"Get an article" ~operation_id:"getArticle"
      ~security:Endpoint.Optional_token ~parameters:[ slug ]
      ~responses:
        (response "200" "Article" Realworld_schema.article_response :: errors);
    Endpoint.put_with_body "/api/articles/:slug" update ~tags:[ "Articles" ]
      ~summary:"Update an article" ~operation_id:"updateArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~body:Realworld_article_input.update
      ~responses:
        (response "200" "Updated article" Realworld_schema.article_response
        :: errors);
    Endpoint.delete "/api/articles/:slug" delete ~tags:[ "Articles" ]
      ~summary:"Delete an article" ~operation_id:"deleteArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~responses:
        (Endpoint.response ~status:"204" ~description:"Article deleted" ()
        :: errors);
    Endpoint.post "/api/articles/:slug/favorite" (change_favorite true)
      ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle" ~security:Endpoint.Required_token
      ~parameters:[ slug ]
      ~responses:
        (response "200" "Favorited article" Realworld_schema.article_response
        :: errors);
    Endpoint.delete "/api/articles/:slug/favorite" (change_favorite false)
      ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle" ~security:Endpoint.Required_token
      ~parameters:[ slug ]
      ~responses:
        (response "200" "Unfavorited article" Realworld_schema.article_response
        :: errors);
  ]
