type registration = private
  { email : string;
    username : string;
    password : string }

type credentials = private { email : string; password : string }
type new_article = private New_article of Realworld.new_article
type article_update = private Article_update of Realworld.article_update
type comment = private Comment of string

type user_update = private
  { email : string option;
    username : string option;
    password : string option;
    bio : string option option;
    image : string option option }

val registration :
  email:string -> username:string -> password:string -> registration Validation.t

val credentials : email:string -> password:string -> credentials Validation.t

val user_update :
  email:string option ->
  username:string option ->
  password:string option ->
  bio:string option option ->
  image:string option option ->
  user_update Validation.t

val new_article :
  title:string ->
  description:string ->
  body:string ->
  tag_list:string list ->
  new_article Validation.t

val article_update :
  title:string option ->
  description:string option ->
  body:string option ->
  tag_list:string list option ->
  article_update Validation.t

val comment_body : string -> comment Validation.t

val pagination :
  limit:string option -> offset:string option -> (int32 * int32) Validation.t
