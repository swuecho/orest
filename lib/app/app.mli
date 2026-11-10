(** Application composition shared by the executable and in-process tests.

    [bin/main.ml] supplies the PostgreSQL adapters and production runtime services;
    tests supply the same adapters on a test database, with fast fakes only for the
    password hasher and key secrets. Both obtain the same endpoint list and the same
    middleware stack, so what the router test suite exercises is what the server runs.
*)

type ports = {
  accounts : Account_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
  api_keys : Api_key_port.t;
  transaction : Transaction_port.t;
}
(** One implementation of every outbound port, plus the transaction boundary that spans
    them. The four repository ports serve single operations and reads; [transaction]
    supplies scoped replacements for writes that must commit or roll back together. *)

type runtime = {
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  api_key_secret : Api_key_secret.t;
  readiness : unit -> unit App_effect.t;
}
(** Process-level services that are neither configuration nor persistence. *)

val endpoints : runtime:runtime -> ports -> Endpoint.t list
(** Every documented endpoint: health, account, workspace, and registry. *)

val specs : unit -> Spec.any list
(** The spec of every operation {!endpoints} serves, in the same order. Both are read
    from the controllers' one list of deferred endpoints, so they cannot disagree, and
    reading the specs wires nothing: no runtime, no ports, no database. *)

val contracts : unit -> Openapi.Api_contract.operation list
(** The contract of {!specs}. The OpenAPI export, the generated indices, the mock
    server, and the contract check use it. *)

val api_title : string
(** The title of the OpenAPI document and the documentation page. *)

val auth_rate_limit :
  trusted_proxies:Unix.inet_addr list -> Rate_limit.t -> Dream.middleware
(** [auth_rate_limit ~trusted_proxies t] limits the credential endpoints
    ([POST /api/users] and [POST /api/users/login]) by client address, so repeated
    password hashing cannot be used to exhaust the process. A request from one of
    [trusted_proxies] is attributed to the client it forwards for (see
    {!Orest_web_runtime.Rate_limit.client_address}). Pass it to
    {!Orest_web_runtime.Server.run} [~middleware]. *)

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
