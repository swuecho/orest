let query ?description name =
  Request_decoder.optional_query ?description ~name ~schema:Endpoint.string_schema
    Request_decoder.string

let pagination_request =
  let open Request_decoder.Syntax in
  let request =
    let+ limit = query ~description:"Maximum number of articles (1-100)" "limit"
    and+ offset = query ~description:"Number of articles to skip" "offset" in
    (limit, offset)
  in
  Request_decoder.validate
    (fun (limit, offset) -> Realworld_article_dto.validate_pagination ~limit ~offset)
    request

let list_request =
  let open Request_decoder.Syntax in
  let+ tag = query ~description:"Filter by tag" "tag"
  and+ author = query ~description:"Filter by author username" "author"
  and+ favorited_by = query ~description:"Filter by favoriting username" "favorited"
  and+ limit, offset = pagination_request in
  ({ tag; author; favorited_by; limit; offset } : Realworld.article_filters)

let slug_request =
  Request_decoder.path ~name:"slug" ~schema:Endpoint.string_schema Slug.parse

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let list viewer filters _request =
    service.list ~viewer_id:(Realworld_auth.optional_user_id viewer) filters
  in
  let feed authenticated (limit, offset) _request =
    service.feed ~viewer_id:(Realworld_auth.user_id authenticated) ~limit ~offset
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
    Endpoint.Json.get_with_auth_request "/api/articles/feed" feed ~tags:[ "Articles" ]
      ~summary:"Get the current user's feed" ~operation_id:"getArticleFeed"
      ~auth:(Realworld_auth.required authenticate)
      ~request:pagination_request
      ~response:(article_list_response "Article feed")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.get_with_auth_request "/api/articles" list ~tags:[ "Articles" ]
      ~summary:"List articles" ~operation_id:"listArticles"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:list_request
      ~response:(article_list_response "Articles")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.post_with_auth "/api/articles" create ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~body:Realworld_article_endpoint.create_body
      ~response:(article_response ~status:`Created "Created article")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.Json.get_with_auth_request "/api/articles/:slug" get ~tags:[ "Articles" ]
      ~summary:"Get an article" ~operation_id:"getArticle"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:slug_request ~response:(article_response "Article")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.put_with_auth_request "/api/articles/:slug" update
      ~tags:[ "Articles" ] ~summary:"Update an article" ~operation_id:"updateArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request ~body:Realworld_article_endpoint.update_body
      ~response:(article_response "Updated article")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.No_content.delete_with_auth_request "/api/articles/:slug" delete
      ~tags:[ "Articles" ] ~summary:"Delete an article" ~operation_id:"deleteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request ~error_responses:errors ~respond_error;
    Endpoint.Json.post_result_with_auth_request "/api/articles/:slug/favorite"
      (change_favorite true) ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request
      ~response:(article_response "Favorited article")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.delete_with_auth_request "/api/articles/:slug/favorite"
      (change_favorite false) ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle"
      ~auth:(Realworld_auth.required authenticate)
      ~request:slug_request
      ~response:(article_response "Unfavorited article")
      ~error_responses:errors ~respond_error;
  ]
