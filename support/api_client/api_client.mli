(** A transport-agnostic client for a contract described by {!Openapi.Api_contract}.

    The client turns one {!Openapi.Api_contract.operation} plus the values for its path,
    query, and header parameters and its JSON body into a single HTTP exchange and
    interprets the response. A {!transport} performs the exchange; {!dream_transport}
    runs it in-process against a Dream handler, so the same client code works in tests
    and can be adapted to a network transport without touching the call sites.

    The client is deliberately JSON-level: an {!Openapi.Api_contract.operation} carries
    JSON Schemas, not application types, so bodies and JSON responses are
    [Yojson.Safe.t]. What the contract {i does} type is the shape of the call: the
    operation id, the parameter names, their location, and whether each is required.
    Generated clients (see [Client_generator]) surface those as labelled arguments, so a
    contract change is a compile error at the call site. *)

type request = {
  method_ : string;  (** Upper-case HTTP method, such as ["GET"]. *)
  url : string;  (** The absolute URL, query string included. *)
  headers : (string * string) list;
  body : string option;
}

type response = { status : int; headers : (string * string) list; body : string }

type transport = request -> (response, string) result Lwt.t
(** Performs one exchange. A transport reports a transport-level problem as [Error] with
    a private diagnostic; an HTTP error status is a successful exchange and is
    interpreted by the client. *)

type error =
  | Unknown_operation of { operation_id : string }
      (** The operation id is not in the client's contract. Generated clients make this
          unreachable. *)
  | Transport of { operation_id : string; diagnostic : string }
  | Missing_parameter of { operation_id : string; name : string; location : string }
      (** A parameter the contract marks required was not supplied. *)
  | Unexpected_status of { operation_id : string; status : int; body : string }
      (** The response status is not a documented success status. *)
  | Invalid_response of { operation_id : string; message : string }
      (** A success response whose body could not be decoded as its documented schema.
      *)

val pp_error : Format.formatter -> error -> unit
(** A short, diagnostic-free rendering for logs and test failures. *)

type t
(** A client bound to a transport, a base URL, authentication, and a contract. *)

val make :
  ?auth:(unit -> string option) ->
  ?headers:(string * string) list ->
  transport:transport ->
  base_url:string ->
  operations:Api_contract.operation list ->
  unit ->
  t
(** [make ~transport ~base_url ~operations ()] builds a client. [base_url] may carry a
    trailing slash, which is ignored. [operations] is the same list the server was built
    from — {!Orest_web.Endpoint.contracts} — so the client and the server cannot
    disagree. [auth] is read on every call; it returns the raw credential, and the
    client formats the [Authorization] header from the operation's documented scheme.
    [headers] are added to every request.

    Raises [Invalid_argument] if two operations share an operation id. *)

val call :
  ?path:(string * string) list ->
  ?query:(string * string) list ->
  ?headers:(string * string) list ->
  ?body:Yojson.Safe.t ->
  operation_id:string ->
  t ->
  (Yojson.Safe.t option, error) result Lwt.t
(** [call ~operation_id ~path ~query ~headers ~body client] performs one operation. Path
    and query values are percent-encoded; header values are sent verbatim. Required
    parameters the contract declares are validated before the request is sent. [Ok None]
    is a documented success response with no JSON body, such as [204]. *)

val call_json :
  ?path:(string * string) list ->
  ?query:(string * string) list ->
  ?headers:(string * string) list ->
  ?body:Yojson.Safe.t ->
  operation_id:string ->
  t ->
  (Yojson.Safe.t, error) result Lwt.t
(** Like {!call} but expects a JSON body; a body-less success is an {!Invalid_response}.
*)

val json_decoder : Yojson.Safe.t -> (Yojson.Safe.t, string) result
(** The identity decoder, for a caller that wants the raw JSON a typed call otherwise
    decodes. *)

val call_decode :
  ?path:(string * string) list ->
  ?query:(string * string) list ->
  ?headers:(string * string) list ->
  ?body:Yojson.Safe.t ->
  operation_id:string ->
  decode:(Yojson.Safe.t -> ('a, string) result) ->
  t ->
  ('a, error) result Lwt.t
(** Like {!call_json} but runs [decode] on the success body, so the result carries an
    application value instead of [Yojson.Safe.t]. [decode] is inferred from the
    application's own DTO ([My_dto.of_yojson]), so the client invents no types of its
    own; the contract's JSON Schema is not inverted into an OCaml type. A decode failure
    is an {!Invalid_response}. Generated JSON operations pass a [~decode] argument, so
    the same shape-typed facade returns a typed payload. *)

val call_unit :
  ?path:(string * string) list ->
  ?query:(string * string) list ->
  ?headers:(string * string) list ->
  ?body:Yojson.Safe.t ->
  operation_id:string ->
  t ->
  (unit, error) result Lwt.t
(** Like {!call} for an operation whose success carries no body. *)

val dream_transport : Dream.handler -> transport
(** Runs the exchange in-process through a Dream handler, without a socket. This is the
    transport a test or a same-process consumer uses; a network deployment supplies its
    own transport. *)
