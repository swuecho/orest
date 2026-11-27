(* Contract conformance for tests. A response handler can drift from the schema the
   contract documents for it — a renamed field, a missing required one, a value outside a
   documented enum — and no type checks it because the wire value is built by a codec,
   not the type. {!send} runs a request through the HTTP harness and validates the
   response body against the matched operation's schema, so those drifts fail a test.
   {!check_request} does the same for a request body, for tests that exercise the
   documented input. *)

type direction = [ `Request | `Response ]

type failure = {
  operation_id : string;
  direction : direction;
  errors : Json_schema.error list;
}

val pp_failure : Format.formatter -> failure -> unit

val find_operation :
  Api_contract.operation list ->
  method_:Dream.method_ ->
  target:string ->
  Api_contract.operation option
(** The operation whose path template and method match [target], ignoring a query
    string. [target] is the concrete request path; the operation's path uses Dream's
    [/:name] parameter form. *)

val check_request :
  Api_contract.operation list ->
  method_:Dream.method_ ->
  target:string ->
  json:string option ->
  failure list
(** Validates a JSON request body against the matched operation's documented request
    body, when it has one. An unmatched operation, a bodyless one, or one whose body is
    not JSON (a form) yields no failure. *)

val check_response :
  Api_contract.operation list ->
  method_:Dream.method_ ->
  target:string ->
  status:int ->
  body:string ->
  failure list
(** Validates a response against the matched operation's documented responses. A
    documented JSON response is validated against its schema (and an empty body fails);
    a documented non-JSON response or one with no schema passes. An undocumented status
    is a failure unless the operation documents a [default] response (such as
    {!Orest_web.Response.http}) or the status is a server-level middleware response
    ([304] on [GET] or [429]). *)

val send :
  Dream.handler ->
  Api_contract.operation list ->
  ?token_scheme:string ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Dream.method_ ->
  string ->
  Http_harness.reply
(** [send handler operations ...] is {!Http_harness.send}, but the response body is
    validated against the matched operation's schema and a mismatch raises [Failure]
    with the operation id, the direction, and every violation. *)

val transport :
  Api_contract.operation list -> Api_client.transport -> Api_client.transport
(** [transport operations inner] is [inner], with the request body and the response body
    of every exchange validated as {!check_request} and {!check_response} do; a mismatch
    raises [Failure] as {!send}'s does. A typed client in a test uses it, so its calls
    are checked against the contract like {!send}'s raw requests. *)
