(** Persistence for the application's accounts. *)

type t = {
  create :
    email:Email.t ->
    username:Username.t ->
    password_hash:Password_hash.t ->
    Account.t App_effect.t;
      (** Fails with {!App_error.Conflict} when the email or username is taken. *)
  by_email : Email.t -> Account.login_record option App_effect.t;
  by_username : Username.t -> Account.t option App_effect.t;
  by_id : User_id.t -> Account.t option App_effect.t;
  update : User_id.t -> Account.update -> Account.t option App_effect.t;
}
