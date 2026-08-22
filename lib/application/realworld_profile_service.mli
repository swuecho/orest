type t = private
  { get : viewer_id:int64 option -> string -> (Realworld.profile, App_error.t) result Lwt.t;
    follow : follower_id:int64 -> string -> (Realworld.profile, App_error.t) result Lwt.t;
    unfollow : follower_id:int64 -> string -> (Realworld.profile, App_error.t) result Lwt.t }

val create : Realworld_repository.profiles -> t
