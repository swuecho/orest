(** Validated inputs the account service accepts. *)

type registration = {
  email : Email.t;
  username : Username.t;
  password : New_password.t;
}

type credentials = { email : Email.t; password : Password.t }

type update = {
  email : Email.t option;
  username : Username.t option;
  password : New_password.t option;
  bio : string option option;
  image : string option option;
}
