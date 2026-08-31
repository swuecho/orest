type editable_article = { actor : User_id.t }
type deletable_comment = { actor : User_id.t }

let article ~actor (view : Realworld_article_view.t) :
    (editable_article, App_error.t) result =
  if Realworld_article.can_be_modified_by actor view.article then Ok { actor }
  else Error (App_error.Forbidden "article")

let article_actor (authorization : editable_article) = authorization.actor

let comment ~actor ~(article : Realworld_article_view.t)
    (view : Realworld_comment_view.t) : (deletable_comment, App_error.t) result =
  if not (Realworld_comment.belongs_to_article article.article view.comment) then
    Error (App_error.Not_found "comment")
  else if not (Realworld_comment.can_be_deleted_by actor view.comment) then
    Error (App_error.Forbidden "comment")
  else Ok { actor }

let comment_actor (authorization : deletable_comment) = authorization.actor
