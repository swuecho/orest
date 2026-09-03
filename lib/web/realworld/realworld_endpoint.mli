(** RealWorld authentication and HTTP error policy. *)

type authenticate = Realworld.user Authentication.authenticate
type authenticated = Realworld.user Authentication.authenticated

val public : unit Authentication.policy
val optional : authenticate -> authenticated option Authentication.policy
val required : authenticate -> authenticated Authentication.policy
val user : authenticated -> Realworld.user
val user_id : authenticated -> User_id.t
val encoded_token : authenticated -> string
val optional_user_id : authenticated option -> User_id.t option
val standard_error_responses : Endpoint.response list
val policy : Endpoint.policy

val slug : Slug.t Route.param
(** The [:slug] path parameter shared by article and comment routes. *)

val username : Username.t Route.param
(** The [:username] path parameter of profile routes. *)
