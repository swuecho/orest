let endpoints ~(users : Realworld_user_service.t)
    ~(profiles : Realworld_profile_service.t)
    ~(articles : Realworld_article_service.t)
    ~(comments : Realworld_comment_service.t)
    ~(tags : Realworld_tag_service.t) =
  let authenticate = users.authenticate in
  Realworld_user_controller.endpoints users
  @ Realworld_profile_controller.endpoints ~authenticate profiles
  @ Realworld_article_controller.endpoints ~authenticate articles
  @ Realworld_comment_controller.endpoints ~authenticate comments
  @ Realworld_tag_controller.endpoints tags
