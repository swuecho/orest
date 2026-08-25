type registration = { email : Email.t; username : Username.t; password : string }
type credentials = { email : Email.t; password : string }

type update = {
  email : Email.t option;
  username : Username.t option;
  password : string option;
  bio : string option option;
  image : string option option;
}
