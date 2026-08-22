module Endpoint = Realworld_endpoint

let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_validation.pagination
    ~limit:(Dream.query request "limit") ~offset:(Dream.query request "offset")

let routes ~(service : Realworld_service.t) =
  let login =
    Endpoint.decode Realworld_dto.login_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_validation.credentials
         ~email:body.user.email ~password:body.user.password)
    @@ fun credentials request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_dto.user_json user token)
      (service.login credentials)
  in
  let register =
    Endpoint.decode Realworld_dto.registration_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_validation.registration ~email:body.user.email
         ~username:body.user.username ~password:body.user.password)
    @@ fun registration request ->
    Endpoint.respond request ~status:`Created
      (fun (user, token) -> Realworld_dto.user_json user token)
      (service.register registration)
  in
  let current_user =
    Endpoint.required_user service
    @@ fun user request ->
    let token = Option.value ~default:"" (Realworld_http.token request) in
    Http.json (Realworld_dto.user_json user token)
  in
  let update_user =
    Endpoint.required_user service
    @@ fun user ->
    Endpoint.decode Realworld_dto.update_user_request_of_yojson
    @@ fun body ->
    let update = body.user in
    let nullable = function
      | Realworld_dto.Absent -> None
      | Realworld_dto.Present value -> Some value
    in
    Endpoint.validate
      (Realworld_validation.user_update ~email:update.email
         ~username:update.username ~password:update.password
         ~bio:(nullable update.bio) ~image:(nullable update.image))
    @@ fun command request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_dto.user_json user token)
      (service.update_user user.id command)
  in
  let get_profile =
    Endpoint.optional_user service
    @@ fun viewer request ->
    Endpoint.respond request Realworld_dto.profile_response
      (service.profile ~viewer_id:(Option.map user_id viewer)
         (Dream.param request "username"))
  in
  let change_follow follow =
    Endpoint.required_user service
    @@ fun user request ->
    let operation = if follow then service.follow else service.unfollow in
    Endpoint.respond request Realworld_dto.profile_response
      (operation ~follower_id:user.id (Dream.param request "username"))
  in
  let list_articles =
    Endpoint.optional_user service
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
          (fun (articles, count) ->
            Realworld_dto.articles_response articles count)
          (service.list_articles ~viewer_id:(Option.map user_id viewer) filters))
      request
  in
  let feed =
    Endpoint.required_user service
    @@ fun user request ->
    Endpoint.validate (pagination request)
      (fun (limit, offset) request ->
        Endpoint.respond request
          (fun (articles, count) ->
            Realworld_dto.articles_response articles count)
          (service.feed ~viewer_id:user.id ~limit ~offset))
      request
  in
  let create_article =
    Endpoint.required_user service
    @@ fun user ->
    Endpoint.decode Realworld_dto.new_article_request_of_yojson
    @@ fun body ->
    let article = body.article in
    Endpoint.validate
      (Realworld_validation.new_article ~title:article.title
         ~description:article.description ~body:article.body
         ~tag_list:article.tagList)
    @@ fun command request ->
    Endpoint.respond request ~status:`Created Realworld_dto.article_response
      (service.create_article ~author_id:user.id command)
  in
  let get_article =
    Endpoint.optional_user service
    @@ fun viewer request ->
    Endpoint.respond request Realworld_dto.article_response
      (service.article ~viewer_id:(Option.map user_id viewer)
         (Dream.param request "slug"))
  in
  let update_article =
    Endpoint.required_user service
    @@ fun user ->
    Endpoint.decode Realworld_dto.update_article_request_of_yojson
    @@ fun body ->
    let article = body.article in
    let tag_list =
      match article.tagList with
      | Realworld_dto.Tags_absent -> None
      | Realworld_dto.Tags_present tags -> Some tags
    in
    Endpoint.validate
      (Realworld_validation.article_update ~title:article.title
         ~description:article.description ~body:article.body ~tag_list)
    @@ fun command request ->
    Endpoint.respond request Realworld_dto.article_response
      (service.update_article ~user_id:user.id
         ~slug:(Dream.param request "slug") command)
  in
  let delete_article =
    Endpoint.required_user service
    @@ fun user request ->
    Endpoint.no_content request
      (service.delete_article ~user_id:user.id
         ~slug:(Dream.param request "slug"))
  in
  let change_favorite favorite =
    Endpoint.required_user service
    @@ fun user request ->
    let operation = if favorite then service.favorite else service.unfavorite in
    Endpoint.respond request Realworld_dto.article_response
      (operation ~user_id:user.id ~slug:(Dream.param request "slug"))
  in
  let list_comments =
    Endpoint.optional_user service
    @@ fun viewer request ->
    Endpoint.respond request Realworld_dto.comments_response
      (service.comments ~viewer_id:(Option.map user_id viewer)
         ~slug:(Dream.param request "slug"))
  in
  let create_comment =
    Endpoint.required_user service
    @@ fun user ->
    Endpoint.decode Realworld_dto.new_comment_request_of_yojson
    @@ fun body ->
    Endpoint.validate (Realworld_validation.comment_body body.comment.body)
    @@ fun comment request ->
    Endpoint.respond request ~status:`Created Realworld_dto.comment_response
      (service.create_comment ~user_id:user.id
         ~slug:(Dream.param request "slug") comment)
  in
  let delete_comment =
    Endpoint.required_user service
    @@ fun user ->
    Endpoint.int64_param "id"
    @@ fun id request ->
    Endpoint.no_content request
      (service.delete_comment ~user_id:user.id
         ~slug:(Dream.param request "slug") ~id)
  in
  let tags request =
    Endpoint.respond request Realworld_dto.tags_response (service.tags ())
  in
  [ Dream.post "/api/users/login" login;
    Dream.post "/api/users" register;
    Dream.get "/api/user" current_user;
    Dream.put "/api/user" update_user;
    Dream.get "/api/profiles/:username" get_profile;
    Dream.post "/api/profiles/:username/follow" (change_follow true);
    Dream.delete "/api/profiles/:username/follow" (change_follow false);
    Dream.get "/api/articles/feed" feed;
    Dream.get "/api/articles" list_articles;
    Dream.post "/api/articles" create_article;
    Dream.get "/api/articles/:slug" get_article;
    Dream.put "/api/articles/:slug" update_article;
    Dream.delete "/api/articles/:slug" delete_article;
    Dream.get "/api/articles/:slug/comments" list_comments;
    Dream.post "/api/articles/:slug/comments" create_comment;
    Dream.delete "/api/articles/:slug/comments/:id" delete_comment;
    Dream.post "/api/articles/:slug/favorite" (change_favorite true);
    Dream.delete "/api/articles/:slug/favorite" (change_favorite false);
    Dream.get "/api/tags" tags ]
