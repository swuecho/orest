let query ?description ~schema ~parse name =
  Parameter.optional_query ?description ~name (Parameter.Codec.make ~schema parse)
  |> Request_decoder.parameter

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

let endpoints ~authenticate (service : Realworld_article_service.t) =
  let list context =
    let viewer = Handler_context.auth context in
    let filters = Handler_context.params context in
    service.list ~viewer_id:(Realworld_endpoint.optional_user_id viewer) filters
  in
  let feed context =
    let authenticated = Handler_context.auth context in
    let pagination = Handler_context.params context in
    service.feed ~viewer_id:(Realworld_endpoint.user_id authenticated) pagination
  in
  let create context =
    let authenticated = Handler_context.auth context in
    let command = Handler_context.body context in
    service.create ~author_id:(Realworld_endpoint.user_id authenticated) command
  in
  let get slug context =
    let viewer = Handler_context.auth context in
    service.get ~viewer_id:(Realworld_endpoint.optional_user_id viewer) slug
  in
  let update slug context =
    let authenticated = Handler_context.auth context in
    let command = Handler_context.body context in
    service.update ~user_id:(Realworld_endpoint.user_id authenticated) ~slug command
  in
  let delete slug context =
    let authenticated = Handler_context.auth context in
    service.delete ~user_id:(Realworld_endpoint.user_id authenticated) ~slug
  in
  let change_favorite favorite slug context =
    let authenticated = Handler_context.auth context in
    let operation = if favorite then service.favorite else service.unfavorite in
    operation ~user_id:(Realworld_endpoint.user_id authenticated) ~slug
  in
  let article_response ?status description =
    Endpoint.json_response ?status ~description Realworld_article_dto.response_codec
  in
  let article_list_response description =
    Endpoint.json_response ~description Realworld_article_dto.list_response_codec
  in
  let policy = Realworld_endpoint.policy in
  [
    Endpoint.Json.get
      Route.(root / "api" / "articles" / "feed")
      feed ~tags:[ "Articles" ] ~summary:"Get the current user's feed"
      ~operation_id:"getArticleFeed"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:pagination_request
      ~response:(article_list_response "Article feed")
      ~policy;
    Endpoint.Json.get
      Route.(root / "api" / "articles")
      list ~tags:[ "Articles" ] ~summary:"List articles" ~operation_id:"listArticles"
      ~auth:(Realworld_endpoint.optional authenticate)
      ~request:list_request
      ~response:(article_list_response "Articles")
      ~policy;
    Endpoint.Json.post
      Route.(root / "api" / "articles")
      create ~request:Endpoint.no_request ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle"
      ~auth:(Realworld_endpoint.required authenticate)
      ~body:Realworld_article_endpoint.create_body
      ~response:(article_response ~status:`Created "Created article")
      ~policy;
    Endpoint.Json.get
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      get ~tags:[ "Articles" ] ~summary:"Get an article" ~operation_id:"getArticle"
      ~auth:(Realworld_endpoint.optional authenticate)
      ~request:Endpoint.no_request ~response:(article_response "Article") ~policy;
    Endpoint.Json.put
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      update ~tags:[ "Articles" ] ~summary:"Update an article"
      ~operation_id:"updateArticle"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request ~body:Realworld_article_endpoint.update_body
      ~response:(article_response "Updated article")
      ~policy;
    Endpoint.No_content.delete
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      delete ~tags:[ "Articles" ] ~summary:"Delete an article"
      ~operation_id:"deleteArticle"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request ~policy;
    Endpoint.Json.post_result
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "favorite")
      (change_favorite true) ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request
      ~response:(article_response "Favorited article")
      ~policy;
    Endpoint.Json.delete
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "favorite")
      (change_favorite false) ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:Endpoint.no_request
      ~response:(article_response "Unfavorited article")
      ~policy;
  ]
