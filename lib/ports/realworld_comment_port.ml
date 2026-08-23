type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type t =
  { create :
      author_id:User_id.t ->
      slug:Slug.t ->
      body:string ->
      Comment_id.t result_lwt;
    get :
      viewer_id:User_id.t option ->
      Comment_id.t ->
      Realworld.comment option result_lwt;
    list :
      viewer_id:User_id.t option ->
      slug:Slug.t ->
      Realworld.comment list result_lwt;
    delete : author_id:User_id.t -> id:Comment_id.t -> unit result_lwt }
