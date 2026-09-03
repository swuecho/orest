let endpoints ~(users : Realworld_user_service.t)
    ~(profiles : Realworld_profile_service.t) ~(articles : Realworld_article_service.t)
    ~(comments : Realworld_comment_service.t) ~(tags : Realworld_tag_service.t) =
  let auth = Realworld_endpoint.authentication users.authenticate in
  Realworld_user_controller.endpoints users
  @ Realworld_profile_controller.endpoints ~auth profiles
  @ Realworld_article_controller.endpoints ~auth articles
  @ Realworld_comment_controller.endpoints ~auth comments
  @ Realworld_tag_controller.endpoints tags
