type 'a result_lwt = ('a, App_error.t) result Lwt.t

type t = {
  create :
    author_id:User_id.t -> slug:Slug.t -> body:Comment_body.t -> Comment_id.t result_lwt;
  get :
    viewer_id:User_id.t option ->
    Comment_id.t ->
    Realworld_comment_view.t option result_lwt;
  list :
    viewer_id:User_id.t option ->
    slug:Slug.t ->
    Realworld_comment_view.t list result_lwt;
  delete : author_id:User_id.t -> id:Comment_id.t -> unit result_lwt;
}
