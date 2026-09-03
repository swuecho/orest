(** Application composition shared by the executable and in-process tests.

    [bin/main.ml] supplies PostgreSQL adapters and production runtime services; tests
    supply in-memory fakes. Both obtain the same endpoint list and the same middleware
    stack, so what the router test suite exercises is what the server runs. *)

type ports = {
  todos : Todo_repository.t;
  users : Realworld_user_port.t;
  profiles : Realworld_profile_port.t;
  articles : Realworld_article_port.t;
  comments : Realworld_comment_port.t;
  tags : Realworld_tag_port.t;
}
(** One implementation of every outbound port. *)

type runtime = {
  randomness : Runtime.Randomness.t;
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  readiness : unit -> unit App_effect.t;
}
(** Process-level services that are neither configuration nor persistence. *)

val endpoints : config:Config.t -> runtime:runtime -> ports -> Endpoint.t list
(** Every documented endpoint: health, Todo, and RealWorld. *)

val handler :
  ?logger:bool ->
  config:Config.t ->
  shutdown:Server_shutdown.t ->
  runtime:runtime ->
  ports ->
  Dream.handler
(** The complete HTTP handler served by the executable: shutdown tracking, request
    correlation via [X-Request-Id], request logging (unless [logger] is [false]), CORS,
    the configured JSON body limit, OPTIONS handling, API documentation, and every
    route. *)
