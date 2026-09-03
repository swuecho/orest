(** Typed inputs delivered to an endpoint handler. *)

type ('auth, 'params, 'body) t

val create :
  auth:'auth ->
  params:'params ->
  body:'body ->
  request:Dream.request ->
  ('auth, 'params, 'body) t

val auth : ('auth, 'params, 'body) t -> 'auth
val params : ('auth, 'params, 'body) t -> 'params
val body : ('auth, 'params, 'body) t -> 'body
val request : ('auth, 'params, 'body) t -> Dream.request
