type t = private {
  create :
    author_id:User_id.t ->
    Realworld.new_article ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  get :
    viewer_id:User_id.t option ->
    Slug.t ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  list :
    viewer_id:User_id.t option ->
    Realworld.article_filters ->
    (Realworld.article list * int64, Use_case_error.t) result Lwt.t;
  feed :
    viewer_id:User_id.t ->
    limit:int32 ->
    offset:int32 ->
    (Realworld.article list * int64, Use_case_error.t) result Lwt.t;
  update :
    user_id:User_id.t ->
    slug:Slug.t ->
    Realworld.article_update ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  delete : user_id:User_id.t -> slug:Slug.t -> (unit, Use_case_error.t) result Lwt.t;
  favorite :
    user_id:User_id.t -> slug:Slug.t -> (Realworld.article, Use_case_error.t) result Lwt.t;
  unfavorite :
    user_id:User_id.t -> slug:Slug.t -> (Realworld.article, Use_case_error.t) result Lwt.t;
}

val create : randomness:Runtime.Randomness.t -> Realworld_article_port.t -> t
