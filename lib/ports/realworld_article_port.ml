type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type t =
  { create :
      author_id:User_id.t ->
      slug:Slug.t ->
      Realworld.new_article ->
      Article_id.t result_lwt;
    get :
      viewer_id:User_id.t option ->
      Slug.t ->
      Realworld.article option result_lwt;
    list :
      viewer_id:User_id.t option ->
      Realworld.article_filters ->
      (Realworld.article list * int64) result_lwt;
    feed :
      viewer_id:User_id.t ->
      limit:int32 ->
      offset:int32 ->
      (Realworld.article list * int64) result_lwt;
    update :
      author_id:User_id.t ->
      slug:Slug.t ->
      new_slug:Slug.t option ->
      Realworld.article_update ->
      Slug.t option result_lwt;
    delete : author_id:User_id.t -> slug:Slug.t -> unit result_lwt;
    favorite : user_id:User_id.t -> slug:Slug.t -> unit result_lwt;
    unfavorite : user_id:User_id.t -> slug:Slug.t -> unit result_lwt }
