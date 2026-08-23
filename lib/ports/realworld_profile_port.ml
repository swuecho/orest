type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type t =
  { get :
      viewer_id:User_id.t option ->
      Username.t ->
      Realworld.profile option result_lwt;
    follow : follower_id:User_id.t -> Username.t -> unit result_lwt;
    unfollow : follower_id:User_id.t -> Username.t -> unit result_lwt }
