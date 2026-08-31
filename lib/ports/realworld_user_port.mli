type t = {
  create :
    email:Email.t ->
    username:Username.t ->
    password_hash:Password_hash.t ->
    Realworld.user App_effect.t;
  by_email : Email.t -> Realworld.login_record option App_effect.t;
  by_id : User_id.t -> Realworld.user option App_effect.t;
  update : User_id.t -> Realworld.user_update -> Realworld.user option App_effect.t;
}
