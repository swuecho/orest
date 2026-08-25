type t = private {
  register :
    Realworld_user_validation.registration ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  login :
    Realworld_user_validation.credentials ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
  update :
    User_id.t ->
    Realworld_user_validation.update ->
    (Realworld.user * string, App_error.t) result Lwt.t;
}

val create :
  now:(unit -> float) ->
  secret:string ->
  users:Realworld_user_port.t ->
  profiles:Realworld_profile_port.t ->
  t
