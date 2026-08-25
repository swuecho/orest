type create = private Create of Realworld.new_article
type update = private Update of Realworld.article_update

val create :
  title:string ->
  description:string ->
  body:string ->
  tag_list:string list ->
  create Validation.t

val update :
  title:string option ->
  description:string option ->
  body:string option ->
  tag_list:string list option ->
  update Validation.t

val pagination :
  limit:string option -> offset:string option -> (int32 * int32) Validation.t
