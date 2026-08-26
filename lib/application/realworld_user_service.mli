type t = private {
  register :
    Realworld_user_input.registration ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  login :
    Realworld_user_input.credentials ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
  update :
    User_id.t ->
    Realworld_user_input.update ->
    (Realworld.user * string, App_error.t) result Lwt.t;
}

val create :
  clock:Runtime.Clock.t ->
  password_hashing:Runtime.Password_hashing.t ->
  secret:string ->
  users:Realworld_user_port.t ->
  profiles:Realworld_profile_port.t ->
  t
