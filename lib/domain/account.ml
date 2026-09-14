(* The application's authenticated account. It is the principal for every
   team-, project-, and registry-scoped operation and the subject of the workspace
   user directory. *)

type t = {
  id : User_id.t;
  email : Email.t;
  username : Username.t;
  bio : string option;
  image : string option;
}

type login_record = { user : t; password_hash : Password_hash.t }

type update = {
  email : Email.t option;
  username : Username.t option;
  password_hash : Password_hash.t option;
  bio : string option option;
  image : string option option;
}
