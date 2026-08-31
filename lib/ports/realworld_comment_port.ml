type t = {
  create :
    author_id:User_id.t ->
    slug:Slug.t ->
    body:Comment_body.t ->
    Comment_id.t App_effect.t;
  get :
    viewer_id:User_id.t option ->
    Comment_id.t ->
    Realworld_comment_view.t option App_effect.t;
  list :
    viewer_id:User_id.t option ->
    slug:Slug.t ->
    Realworld_comment_view.t list App_effect.t;
  delete : author_id:User_id.t -> id:Comment_id.t -> unit App_effect.t;
}
