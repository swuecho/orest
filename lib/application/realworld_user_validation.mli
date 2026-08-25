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
  email:string -> username:string -> password:string -> registration Validation.t

val credentials : email:string -> password:string -> credentials Validation.t

val update :
  email:string option ->
  username:string option ->
  password:string option ->
  bio:string option option ->
  image:string option option ->
  update Validation.t
