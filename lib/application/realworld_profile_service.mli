type t = private {
  get :
    viewer_id:User_id.t option ->
    Username.t ->
    (Realworld.profile, App_error.t) result Lwt.t;
  follow :
    follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
  unfollow :
    follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
}

val create : Realworld_profile_port.t -> t
