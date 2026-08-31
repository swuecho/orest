type t = {
  get :
    viewer_id:User_id.t option ->
    Username.t ->
    Realworld_profile_view.t option App_effect.t;
  follow : follower_id:User_id.t -> Username.t -> unit App_effect.t;
  unfollow : follower_id:User_id.t -> Username.t -> unit App_effect.t;
}
