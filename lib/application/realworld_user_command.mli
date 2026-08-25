type registration = private {
  email : Email.t;
  username : Username.t;
  password : string;
}

type credentials = private { email : Email.t; password : string }

type update = private {
  email : Email.t option;
  username : Username.t option;
  password : string option;
  bio : string option option;
  image : string option option;
}

val registration :
  email:Email.t -> username:Username.t -> password:string -> registration

val credentials : email:Email.t -> password:string -> credentials

val update :
  email:Email.t option ->
  username:Username.t option ->
  password:string option ->
  bio:string option option ->
  image:string option option ->
  update
