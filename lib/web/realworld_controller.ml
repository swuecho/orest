let routes (services : Realworld_service.t) =
  let authenticate = services.users.authenticate in
  Realworld_user_controller.routes services.users
  @ Realworld_profile_controller.routes ~authenticate services.profiles
  @ Realworld_article_controller.routes ~authenticate services.articles
  @ Realworld_comment_controller.routes ~authenticate services.comments
  @ Realworld_tag_controller.routes services.tags
