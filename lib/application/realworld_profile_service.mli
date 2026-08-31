type t = private {
  get :
    viewer_id:User_id.t option -> Username.t -> Realworld_profile_view.t App_effect.t;
  follow : follower_id:User_id.t -> Username.t -> Realworld_profile_view.t App_effect.t;
  unfollow :
    follower_id:User_id.t -> Username.t -> Realworld_profile_view.t App_effect.t;
}

val create : Realworld_profile_port.t -> t
