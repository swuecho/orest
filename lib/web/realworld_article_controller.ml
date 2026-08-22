module Endpoint = Realworld_endpoint

let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_article_validation.pagination
    ~limit:(Dream.query request "limit") ~offset:(Dream.query request "offset")

let routes ~authenticate (service : Realworld_article_service.t) =
  let list =
    Endpoint.optional_user authenticate
    @@ fun viewer request ->
    Endpoint.validate (pagination request)
      (fun (limit, offset) request ->
        let filters : Realworld.article_filters =
          { tag = Dream.query request "tag";
            author = Dream.query request "author";
            favorited_by = Dream.query request "favorited";
            limit;
            offset }
        in
        Endpoint.respond request
          (fun (articles, count) -> Realworld_article_dto.list_response articles count)
          (service.list ~viewer_id:(Option.map user_id viewer) filters))
      request
  in
  let feed =
    Endpoint.required_user authenticate
    @@ fun user request ->
    Endpoint.validate (pagination request)
      (fun (limit, offset) request ->
        Endpoint.respond request
          (fun (articles, count) -> Realworld_article_dto.list_response articles count)
          (service.feed ~viewer_id:user.id ~limit ~offset))
      request
  in
  let create =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.decode Realworld_article_dto.create_request_of_yojson
    @@ fun body ->
    let article = body.article in
    Endpoint.validate
      (Realworld_article_validation.create ~title:article.title
         ~description:article.description ~body:article.body
         ~tag_list:article.tagList)
    @@ fun command request ->
    Endpoint.respond request ~status:`Created Realworld_article_dto.response
      (service.create ~author_id:user.id command)
  in
  let get =
    Endpoint.optional_user authenticate
    @@ fun viewer ->
    Endpoint.param "slug" Slug.parse
    @@ fun slug request ->
    Endpoint.respond request Realworld_article_dto.response
      (service.get ~viewer_id:(Option.map user_id viewer) slug)
  in
  let update =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.param "slug" Slug.parse
    @@ fun slug ->
    Endpoint.decode Realworld_article_dto.update_request_of_yojson
    @@ fun body ->
    let article = body.article in
    let tag_list =
      match article.tagList with
      | Realworld_article_dto.Tags_absent -> None
      | Realworld_article_dto.Tags_present tags -> Some tags
    in
    Endpoint.validate
      (Realworld_article_validation.update ~title:article.title
         ~description:article.description ~body:article.body ~tag_list)
    @@ fun command request ->
    Endpoint.respond request Realworld_article_dto.response
      (service.update ~user_id:user.id ~slug command)
  in
  let delete =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.param "slug" Slug.parse
    @@ fun slug request ->
    Endpoint.no_content request
      (service.delete ~user_id:user.id ~slug)
  in
  let change_favorite favorite =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.param "slug" Slug.parse
    @@ fun slug request ->
    let operation = if favorite then service.favorite else service.unfavorite in
    Endpoint.respond request Realworld_article_dto.response
      (operation ~user_id:user.id ~slug)
  in
  [ Dream.get "/api/articles/feed" feed;
    Dream.get "/api/articles" list;
    Dream.post "/api/articles" create;
    Dream.get "/api/articles/:slug" get;
    Dream.put "/api/articles/:slug" update;
    Dream.delete "/api/articles/:slug" delete;
    Dream.post "/api/articles/:slug/favorite" (change_favorite true);
    Dream.delete "/api/articles/:slug/favorite" (change_favorite false) ]
