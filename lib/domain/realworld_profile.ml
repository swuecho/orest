type t =
  { id : User_id.t;
    username : Username.t;
    bio : string option;
    image : string option;
    following : bool }
