let pagination_request =
  let open Request_decoder.Syntax in
  let+ limit =
    Request_decoder.optional_query ~name:"limit"
      ~description:"Maximum number of articles (1-100)"
      Parameter.Codec.(refine Pagination.Limit.of_int32 int32)
  and+ offset =
    Request_decoder.optional_query ~name:"offset"
      ~description:"Number of articles to skip"
      Parameter.Codec.(refine Pagination.Offset.of_int32 int32)
  in
  match (limit, offset) with
  | None, None -> Pagination.default
  | _ ->
      Pagination.make
        ~limit:(Option.value limit ~default:Pagination.Limit.default)
        ~offset:(Option.value offset ~default:Pagination.Offset.zero)

let list_request =
  let open Request_decoder.Syntax in
  let username = Parameter.Codec.(refine Username.parse string) in
  let+ tag =
    Request_decoder.optional_query ~name:"tag" ~description:"Filter by tag"
      Parameter.Codec.(refine Article_tag.parse string)
  and+ author =
    Request_decoder.optional_query ~name:"author"
      ~description:"Filter by author username" username
  and+ favorited_by =
    Request_decoder.optional_query ~name:"favorited"
      ~description:"Filter by favoriting username" username
  and+ pagination = pagination_request in
  ({ tag; author; favorited_by; pagination } : Realworld.article_filters)

let endpoints ~(auth : Realworld_endpoint.authentication)
    (service : Realworld_article_service.t) =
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
      ~operation_id:"getArticleFeed" ~auth:auth.required ~request:pagination_request
      ~response:(article_list_response "Article feed")
      ~policy;
    Endpoint.Json.get
      Route.(root / "api" / "articles")
      list ~tags:[ "Articles" ] ~summary:"List articles" ~operation_id:"listArticles"
      ~auth:auth.optional ~request:list_request
      ~response:(article_list_response "Articles")
      ~policy;
    Endpoint.Json.post
      Route.(root / "api" / "articles")
      create ~request:Endpoint.no_request ~tags:[ "Articles" ]
      ~summary:"Create an article" ~operation_id:"createArticle" ~auth:auth.required
      ~body:Realworld_article_endpoint.create_body
      ~response:(article_response ~status:`Created "Created article")
      ~policy;
    Endpoint.Json.get
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      get ~tags:[ "Articles" ] ~summary:"Get an article" ~operation_id:"getArticle"
      ~auth:auth.optional ~request:Endpoint.no_request
      ~response:(article_response "Article") ~policy;
    Endpoint.Json.put
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      update ~tags:[ "Articles" ] ~summary:"Update an article"
      ~operation_id:"updateArticle" ~auth:auth.required ~request:Endpoint.no_request
      ~body:Realworld_article_endpoint.update_body
      ~response:(article_response "Updated article")
      ~policy;
    Endpoint.No_content.delete
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug)
      delete ~tags:[ "Articles" ] ~summary:"Delete an article"
      ~operation_id:"deleteArticle" ~auth:auth.required ~request:Endpoint.no_request
      ~policy;
    Endpoint.Json.post_result
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "favorite")
      (change_favorite true) ~tags:[ "Favorites" ] ~summary:"Favorite an article"
      ~operation_id:"favoriteArticle" ~auth:auth.required ~request:Endpoint.no_request
      ~response:(article_response "Favorited article")
      ~policy;
    Endpoint.Json.delete
      Route.(root / "api" / "articles" /: Realworld_endpoint.slug / "favorite")
      (change_favorite false) ~tags:[ "Favorites" ] ~summary:"Unfavorite an article"
      ~operation_id:"unfavoriteArticle" ~auth:auth.required ~request:Endpoint.no_request
      ~response:(article_response "Unfavorited article")
      ~policy;
  ]
