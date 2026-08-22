open Lwt.Syntax

let respond request ?(status = `OK) encode = function
  | Ok value -> Http.json ~status (encode value)
  | Error error -> Realworld_http.respond_error request error

let user_id (user : Realworld.user) = user.id

let pagination request =
  Realworld_validation.pagination
    ~limit:(Dream.query request "limit") ~offset:(Dream.query request "offset")
  |> Result.map_error (fun errors -> App_error.Validation_errors errors)

let validated request = function
  | Ok value -> Ok value
  | Error errors -> Error (Realworld_http.respond_error request (App_error.Validation_errors errors))

let routes ~(service : Realworld_service.t) =
  let login request =
    let* decoded = Http.decode_body Realworld_dto.login_request_of_yojson request in
    match decoded with
    | Error error -> Realworld_http.respond_error request error
    | Ok body ->
        (match Realworld_validation.credentials ~email:body.user.email ~password:body.user.password
               |> validated request with
         | Error response -> response
         | Ok credentials ->
             let* result = service.login credentials in
             respond request (fun (user, token) -> Realworld_dto.user_json user token) result)
  in
  let register request =
    let* decoded = Http.decode_body Realworld_dto.registration_request_of_yojson request in
    match decoded with
    | Error error -> Realworld_http.respond_error request error
    | Ok body ->
        (match Realworld_validation.registration ~email:body.user.email
                 ~username:body.user.username ~password:body.user.password
               |> validated request with
         | Error response -> response
         | Ok registration ->
             let* result = service.register registration in
             respond request ~status:`Created
               (fun (user, token) -> Realworld_dto.user_json user token) result)
  in
  let current_user request =
    let* result = Realworld_http.required_user service request in
    let token = Option.value ~default:"" (Realworld_http.token request) in
    respond request (fun user -> Realworld_dto.user_json user token) result
  in
  let update_user request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let* decoded = Http.decode_body Realworld_dto.update_user_request_of_yojson request in
        (match decoded with
        | Error error -> Realworld_http.respond_error request error
        | Ok body ->
            let update = body.user in
            let nullable = function
              | Realworld_dto.Absent -> None
              | Realworld_dto.Present value -> Some value
            in
            (match Realworld_validation.user_update ~email:update.email ~username:update.username
                     ~password:update.password ~bio:(nullable update.bio) ~image:(nullable update.image)
                   |> validated request with
             | Error response -> response
             | Ok command ->
                 let* result = service.update_user user.id command in
                 respond request (fun (user, token) -> Realworld_dto.user_json user token) result))
  in
  let get_profile request =
    let* viewer = Realworld_http.optional_user service request in
    match viewer with
    | Error error -> Realworld_http.respond_error request error
    | Ok viewer ->
        let* result = service.profile ~viewer_id:(Option.map user_id viewer) (Dream.param request "username") in
        respond request Realworld_dto.profile_response result
  in
  let change_follow follow request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let operation = if follow then service.follow else service.unfollow in
        let* result = operation ~follower_id:user.id (Dream.param request "username") in
        respond request Realworld_dto.profile_response result
  in
  let list_articles request =
    let* viewer = Realworld_http.optional_user service request in
    match viewer, pagination request with
    | Error error, _ | _, Error error -> Realworld_http.respond_error request error
    | Ok viewer, Ok (limit, offset) ->
        let filters : Realworld.article_filters =
          { tag = Dream.query request "tag"; author = Dream.query request "author";
            favorited_by = Dream.query request "favorited"; limit; offset }
        in
        let* result = service.list_articles ~viewer_id:(Option.map user_id viewer) filters in
        respond request (fun (articles, count) -> Realworld_dto.articles_response articles count) result
  in
  let feed request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated, pagination request with
    | Error error, _ | _, Error error -> Realworld_http.respond_error request error
    | Ok user, Ok (limit, offset) ->
        let* result = service.feed ~viewer_id:user.id ~limit ~offset in
        respond request (fun (articles, count) -> Realworld_dto.articles_response articles count) result
  in
  let create_article request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let* decoded = Http.decode_body Realworld_dto.new_article_request_of_yojson request in
        (match decoded with
        | Error error -> Realworld_http.respond_error request error
        | Ok body ->
            let article = body.article in
            (match Realworld_validation.new_article ~title:article.title
                     ~description:article.description ~body:article.body ~tag_list:article.tagList
                   |> validated request with
             | Error response -> response
             | Ok command ->
                 let* result = service.create_article ~author_id:user.id command in
                 respond request ~status:`Created Realworld_dto.article_response result))
  in
  let get_article request =
    let* viewer = Realworld_http.optional_user service request in
    match viewer with
    | Error error -> Realworld_http.respond_error request error
    | Ok viewer ->
        let* result = service.article ~viewer_id:(Option.map user_id viewer) (Dream.param request "slug") in
        respond request Realworld_dto.article_response result
  in
  let update_article request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let* decoded = Http.decode_body Realworld_dto.update_article_request_of_yojson request in
        (match decoded with
        | Error error -> Realworld_http.respond_error request error
        | Ok body ->
            let article = body.article in
            let tag_list = match article.tagList with
              | Realworld_dto.Tags_absent -> None
              | Realworld_dto.Tags_present tags -> Some tags
            in
            (match Realworld_validation.article_update ~title:article.title
                     ~description:article.description ~body:article.body ~tag_list
                   |> validated request with
             | Error response -> response
             | Ok command ->
                 let* result = service.update_article ~user_id:user.id
                     ~slug:(Dream.param request "slug") command in
                 respond request Realworld_dto.article_response result))
  in
  let delete_article request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let* result = service.delete_article ~user_id:user.id ~slug:(Dream.param request "slug") in
        (match result with Ok () -> Dream.empty `No_Content | Error error -> Realworld_http.respond_error request error)
  in
  let change_favorite favorite request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let operation = if favorite then service.favorite else service.unfavorite in
        let* result = operation ~user_id:user.id ~slug:(Dream.param request "slug") in
        respond request Realworld_dto.article_response result
  in
  let list_comments request =
    let* viewer = Realworld_http.optional_user service request in
    match viewer with
    | Error error -> Realworld_http.respond_error request error
    | Ok viewer ->
        let* result = service.comments ~viewer_id:(Option.map user_id viewer) ~slug:(Dream.param request "slug") in
        respond request Realworld_dto.comments_response result
  in
  let create_comment request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated with
    | Error error -> Realworld_http.respond_error request error
    | Ok user ->
        let* decoded = Http.decode_body Realworld_dto.new_comment_request_of_yojson request in
        (match decoded with
        | Error error -> Realworld_http.respond_error request error
        | Ok body ->
            (match Realworld_validation.comment_body body.comment.body |> validated request with
             | Error response -> response
             | Ok comment_body ->
                 let* result = service.create_comment ~user_id:user.id
                     ~slug:(Dream.param request "slug") comment_body in
                 respond request ~status:`Created Realworld_dto.comment_response result))
  in
  let delete_comment request =
    let* authenticated = Realworld_http.required_user service request in
    match authenticated, Int64.of_string_opt (Dream.param request "id") with
    | Error error, _ -> Realworld_http.respond_error request error
    | _, None -> Realworld_http.respond_error request (App_error.Validation ("id", "is invalid"))
    | Ok user, Some id ->
        let* result = service.delete_comment ~user_id:user.id ~slug:(Dream.param request "slug") ~id in
        (match result with Ok () -> Dream.empty `No_Content | Error error -> Realworld_http.respond_error request error)
  in
  let tags request =
    let* result = service.tags () in
    respond request Realworld_dto.tags_response result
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
