let endpoints (services : Realworld_service.t) =
  let authenticate = services.users.authenticate in
  Realworld_user_controller.endpoints services.users
  @ Realworld_profile_controller.endpoints ~authenticate services.profiles
  @ Realworld_article_controller.endpoints ~authenticate services.articles
  @ Realworld_comment_controller.endpoints ~authenticate services.comments
  @ Realworld_tag_controller.endpoints services.tags
