val endpoints :
  users:Realworld_user_service.t ->
  profiles:Realworld_profile_service.t ->
  articles:Realworld_article_service.t ->
  comments:Realworld_comment_service.t ->
  tags:Realworld_tag_service.t ->
  Endpoint.t list
