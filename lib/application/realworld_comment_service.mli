type t = private {
  create :
    user_id:User_id.t ->
    slug:Slug.t ->
    Comment_body.t ->
    (Realworld.comment, Use_case_error.t) result Lwt.t;
  list :
    viewer_id:User_id.t option ->
    slug:Slug.t ->
    (Realworld.comment list, Use_case_error.t) result Lwt.t;
  delete :
    user_id:User_id.t ->
    slug:Slug.t ->
    id:Comment_id.t ->
    (unit, Use_case_error.t) result Lwt.t;
}

val create :
  find_article:
    (viewer_id:User_id.t option ->
    Slug.t ->
    (Realworld.article option, Use_case_error.t) result Lwt.t) ->
  comments:Realworld_comment_port.t ->
  t
