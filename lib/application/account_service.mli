(** Registration, login, bearer authentication, and account self-update. *)

type t = {
  register : Account_input.registration -> (Account.t * string) App_effect.t;
      (** Creates an account and returns it with a freshly issued token. Fails with
          {!App_error.Conflict} on a duplicate email or username. *)
  login : Account_input.credentials -> (Account.t * string) App_effect.t;
      (** Verifies credentials and returns the account with a token. Fails with
          {!App_error.Invalid_credentials}. *)
  authenticate : string -> Account.t App_effect.t;
      (** Resolves a bearer token to its account; fails with {!App_error.Unauthorized}
          when the token is missing, malformed, expired, or references a deleted
          account. *)
  update : User_id.t -> Account_input.update -> (Account.t * string) App_effect.t;
}

val create :
  tokens:Token_service.t ->
  password_hasher:Password_hasher.t ->
  accounts:Account_port.t ->
  t
