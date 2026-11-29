(** In-process requests against any {!Orest_web.Http.handler}, without a socket.

    Built for test suites: a request is constructed, run through the handler with
    {!Orest_web.Http.test}, and read back as a plain {!reply}. *)

type reply = { status : int; body : string; headers : (string * string) list }

val request :
  ?token_scheme:string ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Http.meth ->
  string ->
  Http.request
(** [request target] builds a test request. [token] adds
    [Authorization: <token_scheme> <token>] ([token_scheme] defaults to [Bearer]);
    [json] sets the body and [Content-Type: application/json]. *)

val send :
  Http.handler ->
  ?token_scheme:string ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Http.meth ->
  string ->
  reply
(** Runs one request through the handler and reads the whole response. *)

val json : reply -> Yojson.Safe.t

val transport : Http.handler -> Api_client.transport
(** [transport handler] is an {!Api_client.transport} that runs each exchange in-process
    through [handler]: the URL's path and query become the request target, a [Host]
    header is added from the URL when the request has none, and the response body is
    read whole. An unsupported method is a transport [Error]. *)
