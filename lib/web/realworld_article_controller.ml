module Handler = Realworld_handler

let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_article_validation.pagination
    ~limit:(Dream.query request "limit") ~offset:(Dream.query request "offset")

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let list =
    Handler.optional_user authenticate
    @@ fun viewer request ->
    Handler.validate (pagination request)
      (fun (limit, offset) request ->
        let filters : Realworld.article_filters =
          { tag = Dream.query request "tag";
            author = Dream.query request "author";
            favorited_by = Dream.query request "favorited";
            limit;
            offset }
        in
        Handler.respond request
          (fun (articles, count) -> Realworld_article_dto.list_response articles count)
          (service.list ~viewer_id:(Option.map user_id viewer) filters))
      request
  in
  let feed =
    Handler.required_user authenticate
    @@ fun user request ->
    Handler.validate (pagination request)
      (fun (limit, offset) request ->
        Handler.respond request
          (fun (articles, count) -> Realworld_article_dto.list_response articles count)
          (service.feed ~viewer_id:user.id ~limit ~offset))
      request
  in
  let create =
    Handler.required_user authenticate
    @@ fun user ->
    Handler.decode Realworld_article_dto.create_request_of_yojson
    @@ fun body ->
    let article = body.article in
    Handler.validate
      (Realworld_article_validation.create ~title:article.title
         ~description:article.description ~body:article.body
         ~tag_list:article.tagList)
    @@ fun command request ->
    Handler.respond request ~status:`Created Realworld_article_dto.response
      (service.create ~author_id:user.id command)
  in
  let get =
    Handler.optional_user authenticate
    @@ fun viewer ->
    Handler.param "slug" Slug.parse
    @@ fun slug request ->
    Handler.respond request Realworld_article_dto.response
      (service.get ~viewer_id:(Option.map user_id viewer) slug)
  in
  let update =
    Handler.required_user authenticate
    @@ fun user ->
    Handler.param "slug" Slug.parse
    @@ fun slug ->
    Handler.decode Realworld_article_dto.update_request_of_yojson
    @@ fun body ->
    let article = body.article in
    let tag_list =
      match article.tagList with
      | Realworld_article_dto.Tags_absent -> None
      | Realworld_article_dto.Tags_present tags -> Some tags
    in
    Handler.validate
      (Realworld_article_validation.update ~title:article.title
         ~description:article.description ~body:article.body ~tag_list)
    @@ fun command request ->
    Handler.respond request Realworld_article_dto.response
      (service.update ~user_id:user.id ~slug command)
  in
  let delete =
    Handler.required_user authenticate
    @@ fun user ->
    Handler.param "slug" Slug.parse
    @@ fun slug request ->
    Handler.no_content request
      (service.delete ~user_id:user.id ~slug)
  in
  let change_favorite favorite =
    Handler.required_user authenticate
    @@ fun user ->
    Handler.param "slug" Slug.parse
    @@ fun slug request ->
    let operation = if favorite then service.favorite else service.unfavorite in
    Handler.respond request Realworld_article_dto.response
      (operation ~user_id:user.id ~slug)
  in
  let query name description =
    Endpoint.parameter ~location:`Query ~name ~description Endpoint.string_schema
  in
  let pagination_parameters =
    [ query "limit" "Maximum number of articles (1-100)";
      query "offset" "Number of articles to skip" ]
  in
  let list_parameters =
    [ query "tag" "Filter by tag"; query "author" "Filter by author username";
      query "favorited" "Filter by favoriting username" ]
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
  [ Endpoint.get "/api/articles/feed" feed ~tags:[ "Articles" ]
      ~summary:"Get the current user's feed" ~operation_id:"getArticleFeed"
      ~security:Endpoint.Required_token ~parameters:pagination_parameters
      ~responses:(response "200" "Article feed" Realworld_schema.article_list_response :: errors);
    Endpoint.get "/api/articles" list ~tags:[ "Articles" ]
      ~summary:"List articles" ~operation_id:"listArticles"
      ~security:Endpoint.Optional_token ~parameters:list_parameters
      ~responses:(response "200" "Articles" Realworld_schema.article_list_response :: errors);
    Endpoint.post "/api/articles" create ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle"
      ~security:Endpoint.Required_token
      ~request_schema:Realworld_schema.create_article_request
      ~responses:(response "201" "Created article" Realworld_schema.article_response :: errors);
    Endpoint.get "/api/articles/:slug" get ~tags:[ "Articles" ]
      ~summary:"Get an article" ~operation_id:"getArticle"
      ~security:Endpoint.Optional_token ~parameters:[ slug ]
      ~responses:(response "200" "Article" Realworld_schema.article_response :: errors);
    Endpoint.make ~meth:`PUT "/api/articles/:slug" update ~tags:[ "Articles" ]
      ~summary:"Update an article" ~operation_id:"updateArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~request_schema:Realworld_schema.update_article_request
      ~responses:(response "200" "Updated article" Realworld_schema.article_response :: errors);
    Endpoint.delete "/api/articles/:slug" delete ~tags:[ "Articles" ]
      ~summary:"Delete an article" ~operation_id:"deleteArticle"
      ~security:Endpoint.Required_token ~parameters:[ slug ]
      ~responses:(Endpoint.response ~status:"204" ~description:"Article deleted" () :: errors);
    Endpoint.post "/api/articles/:slug/favorite" (change_favorite true)
      ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle" ~security:Endpoint.Required_token
      ~parameters:[ slug ]
      ~responses:(response "200" "Favorited article" Realworld_schema.article_response :: errors);
    Endpoint.delete "/api/articles/:slug/favorite" (change_favorite false)
      ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle" ~security:Endpoint.Required_token
      ~parameters:[ slug ]
      ~responses:(response "200" "Unfavorited article" Realworld_schema.article_response :: errors) ]
