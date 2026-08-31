let query ?description ~schema ~parse name =
  Request_decoder.optional_query ?description ~name ~schema parse

let pagination_request =
  let open Request_decoder.Syntax in
  let+ limit =
    query ~description:"Maximum number of articles (1-100)"
      ~schema:Endpoint.integer_schema ~parse:Pagination.Limit.parse "limit"
  and+ offset =
    query ~description:"Number of articles to skip" ~schema:Endpoint.integer_schema
      ~parse:Pagination.Offset.parse "offset"
  in
  match (limit, offset) with
  | None, None -> Pagination.default
  | _ ->
      Pagination.make
        ~limit:(Option.value limit ~default:Pagination.Limit.default)
        ~offset:(Option.value offset ~default:Pagination.Offset.zero)

let list_request =
  let open Request_decoder.Syntax in
  let+ tag =
    query ~description:"Filter by tag" ~schema:Endpoint.string_schema
      ~parse:Article_tag.parse "tag"
  and+ author =
    query ~description:"Filter by author username" ~schema:Endpoint.string_schema
      ~parse:Username.parse "author"
  and+ favorited_by =
    query ~description:"Filter by favoriting username" ~schema:Endpoint.string_schema
      ~parse:Username.parse "favorited"
  and+ pagination = pagination_request in
  ({ tag; author; favorited_by; pagination } : Realworld.article_filters)

let slug_request =
  Request_decoder.path ~name:"slug" ~schema:Endpoint.string_schema Slug.parse

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let list viewer filters _request =
    service.list ~viewer_id:(Realworld_auth.optional_user_id viewer) filters
  in
  let feed authenticated pagination _request =
    service.feed ~viewer_id:(Realworld_auth.user_id authenticated) pagination
  in
  let create authenticated command _request =
    service.create ~author_id:(Realworld_auth.user_id authenticated) command
  in
  let get viewer slug _request =
    service.get ~viewer_id:(Realworld_auth.optional_user_id viewer) slug
  in
  let update authenticated slug command _request =
    service.update ~user_id:(Realworld_auth.user_id authenticated) ~slug command
  in
  let delete authenticated slug _request =
    service.delete ~user_id:(Realworld_auth.user_id authenticated) ~slug
  in
  let change_favorite favorite authenticated slug _request =
    let operation = if favorite then service.favorite else service.unfavorite in
    operation ~user_id:(Realworld_auth.user_id authenticated) ~slug
  in
  let article_response ?status description =
    Endpoint.json_response ?status ~description
      ~schema:Realworld_article_dto.response_openapi_schema
      Realworld_article_dto.response
  in
  let article_list_response description =
    Endpoint.json_response ~description
      ~schema:Realworld_article_dto.list_response_openapi_schema
      (fun (articles, count) -> Realworld_article_dto.list_response articles count)
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  let respond_request_error = Realworld_http.respond_request_error in
  [
    Endpoint.Json.get "/api/articles/feed" feed ~tags:[ "Articles" ]
      ~summary:"Get the current user's feed" ~operation_id:"getArticleFeed"
      ~auth:(Realworld_auth.required authenticate)
      ~request:pagination_request
      ~response:(article_list_response "Article feed")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.get "/api/articles" list ~tags:[ "Articles" ] ~summary:"List articles"
      ~operation_id:"listArticles"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:list_request
      ~response:(article_list_response "Articles")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.post "/api/articles"
      (fun authenticated () -> create authenticated)
      ~request:Endpoint.no_request ~tags:[ "Articles" ] ~summary:"Create an article"
      ~operation_id:"createArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~body:Realworld_article_endpoint.create_body
      ~response:(article_response ~status:`Created "Created article")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.Json.get "/api/articles/:slug" get ~tags:[ "Articles" ]
      ~summary:"Get an article" ~operation_id:"getArticle"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:slug_request ~response:(article_response "Article")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.put "/api/articles/:slug" update ~tags:[ "Articles" ]
      ~summary:"Update an article" ~operation_id:"updateArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request ~body:Realworld_article_endpoint.update_body
      ~response:(article_response "Updated article")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.No_content.delete "/api/articles/:slug" delete ~tags:[ "Articles" ]
      ~summary:"Delete an article" ~operation_id:"deleteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request ~error_responses:errors ~respond_error;
    Endpoint.Json.post_result "/api/articles/:slug/favorite" (change_favorite true)
      ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request
      ~response:(article_response "Favorited article")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.delete "/api/articles/:slug/favorite" (change_favorite false)
      ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request
      ~response:(article_response "Unfavorited article")
      ~error_responses:errors ~respond_error;
  ]
