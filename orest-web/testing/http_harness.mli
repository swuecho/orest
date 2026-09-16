(** In-process requests against any [Dream.handler], without a socket.

    Built for test suites: a request is constructed, run through the handler with
    [Dream.test], and read back as a plain {!reply}. *)

type reply = { status : int; body : string; headers : (string * string) list }

val request :
  ?token_scheme:string ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Dream.method_ ->
  string ->
  Dream.request
(** [request target] builds a test request. [token] adds
    [Authorization: <token_scheme> <token>] ([token_scheme] defaults to [Bearer]);
    [json] sets the body and [Content-Type: application/json]. *)

val send :
  Dream.handler ->
  ?token_scheme:string ->
  ?token:string ->
  ?json:string ->
  ?headers:(string * string) list ->
  ?method_:Dream.method_ ->
  string ->
  reply
(** Runs one request through the handler and reads the whole response. *)

val json : reply -> Yojson.Safe.t
