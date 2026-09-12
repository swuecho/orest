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
  entries : Entry_port.t;
  workspace : Workspace_port.t;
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
(** Every documented endpoint: health, Todo, RealWorld, and registry. *)

val api_title : string
(** The title of the OpenAPI document and the documentation page. *)

val handler :
  ?logger:bool ->
  config:Config.t ->
  shutdown:Server_shutdown.t ->
  runtime:runtime ->
  ports ->
  Dream.handler
(** {!Server.handler} over {!endpoints}: the complete HTTP handler with the framework's
    standard middleware stack. The executable serves the same composition through
    {!Server.run}. *)
