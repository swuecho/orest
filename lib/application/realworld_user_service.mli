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
  tokens:Token_service.t ->
  password_hasher:Password_hasher.t ->
  users:Realworld_user_port.t ->
  profiles:Realworld_profile_port.t ->
  t
