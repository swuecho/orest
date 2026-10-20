(** Drives the complete application handler in-process, without a socket, over a real
    PostgreSQL database.

    The handler is built by {!App.handler} from the same composition the executable
    uses, so routing, path parameters, authentication, error rendering, CORS, and the
    configured body limit are all exercised as deployed. *)

type t = {
  config : Config.t;
  ports : App.ports;
  shutdown : Server_shutdown.t;
  handler : Dream.handler;
  operations : Api_contract.operation list;
}
(** [operations] is the contract of the endpoints [handler] serves, used by {!send} to
    validate responses. *)

type reply = Http_harness.reply = {
  status : int;
  body : string;
  headers : (string * string) list;
}

val config : ?env:(string * string) list -> unit -> Config.t
(** Loads configuration from [env] with the usual defaults. Raises [Invalid_argument] on
    an invalid value so a test fails loudly. *)

val runtime :
  ?readiness:(unit -> unit App_effect.t) -> config:Config.t -> unit -> App.runtime
(** A fast fake password hasher, real JWT tokens signed with the configured secret, and
    a readiness probe that succeeds unless overridden. *)

val create :
  ?env:(string * string) list ->
  ?configure_ports:(App.ports -> App.ports) ->
  ?readiness:(unit -> unit App_effect.t) ->
  unit ->
  t
(** Builds the application over the PostgreSQL adapters on this process's test database,
    emptied first. [configure_ports] runs once on those ports before constructing the
    handler, to replace an operation with one that fails. The ports are also available
    as [harness.ports] for seeding and assertions.

    The test database is built on first use by the migrations in [db/migrations], on the
    server named by [DATABASE_URL] (default: the [docker compose] development database),
    and dropped when the process exits. *)

val ports : unit -> App.ports
(** The PostgreSQL adapters on this process's test database, emptied first: for a test
    of a service rather than of the HTTP surface. *)

val contract_endpoints : unit -> Endpoint.t list
(** The application's endpoints built over adapters whose connection pool never
    connects, since building them calls no port. The tools read [App.contracts] instead;
    this exists so a test can pin that the specs and the served endpoints agree. *)

val request :
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Dream.method_ ->
  string ->
  Dream.request
(** [request target] builds a test request. [token] adds an [Authorization: Bearer]
    header; [json] sets the body and [Content-Type: application/json]. *)

val send :
  t ->
  ?validate:bool ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Dream.method_ ->
  string ->
  reply
(** Runs one request through the handler with [Dream.test]. Unless [validate] is
    [false], the response body is validated against the matched operation's documented
    schema and a mismatch raises [Failure]; this makes every test that goes through the
    harness a contract-conformance test. Pass [~validate:false] only to inspect a
    deliberately non-conformant response. *)

val client : ?token:string -> t -> Orest_web_client.Client.t
(** A typed client for [Orest_web_client.Client.call], over the in-process handler. Its
    exchanges are checked against the contract as {!send}'s are, and [token] is sent to
    every operation that documents one. *)

val json : reply -> Yojson.Safe.t
