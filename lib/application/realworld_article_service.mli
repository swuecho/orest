type t = private {
  create :
    author_id:User_id.t ->
    Realworld.new_article ->
    Realworld_article_view.t App_effect.t;
  get : viewer_id:User_id.t option -> Slug.t -> Realworld_article_view.t App_effect.t;
  list :
    viewer_id:User_id.t option ->
    Realworld.article_filters ->
    (Realworld_article_view.t list * int64) App_effect.t;
  feed :
    viewer_id:User_id.t ->
    limit:int32 ->
    offset:int32 ->
    (Realworld_article_view.t list * int64) App_effect.t;
  update :
    user_id:User_id.t ->
    slug:Slug.t ->
    Realworld.article_update ->
    Realworld_article_view.t App_effect.t;
  delete : user_id:User_id.t -> slug:Slug.t -> unit App_effect.t;
  favorite : user_id:User_id.t -> slug:Slug.t -> Realworld_article_view.t App_effect.t;
  unfavorite : user_id:User_id.t -> slug:Slug.t -> Realworld_article_view.t App_effect.t;
}

val create : randomness:Runtime.Randomness.t -> Realworld_article_port.t -> t
