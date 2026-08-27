type t = {
  id : Comment_id.t;
  article_id : Article_id.t;
  author_id : User_id.t;
  body : Comment_body.t;
  created_at : Ptime.t;
  updated_at : Ptime.t;
  author : Realworld_profile.t;
}

(** A comment URL is nested under an article. Keep that relationship check in
    the domain instead of duplicating identifier comparisons in use cases. *)
let belongs_to_article (article : Realworld_article.t) (comment : t) =
  Article_id.equal comment.article_id article.Realworld_article.id

(** Only the comment author may delete it. *)
let can_be_deleted_by user_id (comment : t) =
  User_id.equal comment.author_id user_id
