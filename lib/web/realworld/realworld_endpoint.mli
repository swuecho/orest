(** RealWorld authentication and HTTP error policy. *)

type authenticate = Realworld.user Authentication.authenticate
type authenticated = Realworld.user Authentication.authenticated

type authentication = Realworld.user Authentication.scheme
(** The [Token] scheme's [optional] and [required] policies. *)

val token_scheme : string
(** The [Authorization] scheme RealWorld clients send: [Token]. *)

val public : unit Authentication.policy

val authentication : authenticate -> authentication
(** Built once per application from the user service's [authenticate] and handed to
    every controller. *)

val user : authenticated -> Realworld.user
val user_id : authenticated -> User_id.t
val encoded_token : authenticated -> string
val optional_user_id : authenticated option -> User_id.t option
val policy : Endpoint.policy

val slug : Slug.t Route.param
(** The [:slug] path parameter shared by article and comment routes. *)

val username : Username.t Route.param
(** The [:username] path parameter of profile routes. *)
