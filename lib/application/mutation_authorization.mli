type editable_article
type deletable_comment

val article :
  actor:User_id.t -> Realworld_article_view.t -> (editable_article, App_error.t) result

val article_actor : editable_article -> User_id.t

val comment :
  actor:User_id.t ->
  article:Realworld_article_view.t ->
  Realworld_comment_view.t ->
  (deletable_comment, App_error.t) result

val comment_actor : deletable_comment -> User_id.t
