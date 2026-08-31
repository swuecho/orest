type update_outcome = Updated of Slug.t | Not_found

type t = {
  create :
    author_id:User_id.t ->
    slug:Slug.t ->
    Realworld.new_article ->
    Article_id.t App_effect.t;
  get :
    viewer_id:User_id.t option -> Slug.t -> Realworld_article_view.t option App_effect.t;
  list :
    viewer_id:User_id.t option ->
    Realworld.article_filters ->
    (Realworld_article_view.t list * int64) App_effect.t;
  feed :
    viewer_id:User_id.t ->
    Pagination.t ->
    (Realworld_article_view.t list * int64) App_effect.t;
  update :
    author_id:User_id.t ->
    slug:Slug.t ->
    new_slug:Slug.t option ->
    Realworld.article_update ->
    update_outcome App_effect.t;
  delete : author_id:User_id.t -> slug:Slug.t -> unit App_effect.t;
  favorite : user_id:User_id.t -> slug:Slug.t -> unit App_effect.t;
  unfavorite : user_id:User_id.t -> slug:Slug.t -> unit App_effect.t;
}
