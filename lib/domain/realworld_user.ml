type t =
  { id : User_id.t;
    email : Email.t;
    username : Username.t;
    bio : string option;
    image : string option }

type login_record = { user : t; password_hash : Password_hash.t }

type update =
  { email : Email.t option;
    username : Username.t option;
    password_hash : Password_hash.t option;
    bio : string option option;
    image : string option option }
