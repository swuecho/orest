(** Drives the complete application handler in-process, without a socket or PostgreSQL.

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
  ?ports:App.ports ->
  ?configure_ports:(App.ports -> App.ports) ->
  ?readiness:(unit -> unit App_effect.t) ->
  unit ->
  t
(** Builds the application over fresh {!Fake_ports} unless [ports] is given.
    [configure_ports] runs once on those ports before constructing the handler; use
    [Fake_ports.with_accounts], [Fake_ports.with_entries], and
    [Fake_ports.with_workspace] to replace only the operations under test. The final
    ports are also available as [harness.ports] for seeding and assertions. *)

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

val json : reply -> Yojson.Safe.t
