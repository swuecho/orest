type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type t =
  { create :
      email:Email.t ->
      username:Username.t ->
      password_hash:Password_hash.t ->
      Realworld.user result_lwt;
    by_email : Email.t -> Realworld.login_record option result_lwt;
    by_id : User_id.t -> Realworld.user option result_lwt;
    update :
      User_id.t -> Realworld.user_update -> Realworld.user option result_lwt }
