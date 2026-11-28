(** Transport-neutral HTTP requests and responses.

    The core, runtime middleware, router, and test harness all operate over these values
    directly, so none of them depend on a specific HTTP server. A server backend such as
    [Orest_http_cohttp] translates wire requests into {!type-request} and writes
    {!type-response} back. A test builds a request directly with {!val:request}. *)

type status =
  [ `Continue
  | `Switching_Protocols
  | `OK
  | `Created
  | `Accepted
  | `Non_Authoritative_Information
  | `No_Content
  | `Reset_Content
  | `Partial_Content
  | `Multiple_Choices
  | `Moved_Permanently
  | `Found
  | `See_Other
  | `Not_Modified
  | `Temporary_Redirect
  | `Permanent_Redirect
  | `Bad_Request
  | `Unauthorized
  | `Payment_Required
  | `Forbidden
  | `Not_Found
  | `Method_Not_Allowed
  | `Not_Acceptable
  | `Proxy_Authentication_Required
  | `Request_Timeout
  | `Conflict
  | `Gone
  | `Length_Required
  | `Precondition_Failed
  | `Payload_Too_Large
  | `URI_Too_Long
  | `Unsupported_Media_Type
  | `Range_Not_Satisfiable
  | `Expectation_Failed
  | `Misdirected_Request
  | `Too_Early
  | `Upgrade_Required
  | `Precondition_Required
  | `Too_Many_Requests
  | `Request_Header_Fields_Too_Large
  | `Unavailable_For_Legal_Reasons
  | `Internal_Server_Error
  | `Not_Implemented
  | `Bad_Gateway
  | `Service_Unavailable
  | `Gateway_Timeout
  | `HTTP_Version_Not_Supported
  | `Status of int ]
(** A response status. The constructors are the standard codes, and [`Status] carries
    any other. The type is structurally the one Dream uses, so a server interpreter
    passes it through unchanged. *)

val status_to_int : [< status ] -> int

val int_to_status : int -> status
(** The named constructor for a standard code, [`Status code] otherwise. *)

type body = { read : unit -> string option Lwt.t; close : unit -> unit Lwt.t }
(** A request body as a pull stream: [read] returns the next chunk, or [None] at the
    end; [close] abandons the rest. *)

val string_body : string -> body
(** A body delivered as one chunk. *)

type meth =
  [ `GET | `POST | `PUT | `PATCH | `DELETE | `HEAD | `OPTIONS | `Other of string ]
(** A request method. [`Other] carries any other method name as received, such as
    ["CONNECT"]. *)

val method_to_string : meth -> string
(** Canonical uppercase HTTP method name, such as ["GET"]. *)

val string_to_method : string -> meth
(** Parses an HTTP method name into {!type-meth}; unknown names become [`Other]. *)

module Field : sig
  type 'a t
  (** A typed key for per-request metadata shared between middleware and handlers (for
      example, the matched endpoint operation or trace context). *)

  val create : ?name:string -> unit -> 'a t
end

type request

val request :
  ?meth:meth ->
  ?target:string ->
  ?client:string ->
  ?headers:(string * string) list ->
  ?query:(string * string) list ->
  ?path_params:(string * string) list ->
  ?request_id:string ->
  ?body_limit:int ->
  ?idempotency:Idempotency.store ->
  ?body:body ->
  unit ->
  request
(** [meth] defaults to [`GET] and [target] to ["/"]. [target] is the request target as
    received, path and query; [query] is the decoded query, which the builder does not
    derive from [target], so a test passes whichever the code under test reads. [client]
    is the peer address, absent by default. [path_params] are the values a router
    matched for the route's parameters. [request_id] correlates log lines with the
    response. [body_limit] is the server's configured body limit; an endpoint's own
    [max_body_bytes] takes precedence, and without either the default applies.
    [idempotency] is the server's store of idempotency keys ({!Idempotency}), used by
    the operations that accept one. [body] defaults to an empty body. *)

val meth : request -> meth

val target : request -> string
(** The request target as received: the path and the query string, still
    percent-encoded, such as ["/rooms/1/messages?before=42"]. *)

val path : request -> string
(** The path part of {!target}, before any [?], still percent-encoded. *)

val client : request -> string option
(** The peer address as the server reports it, such as ["127.0.0.1:52144"]. A proxy's
    forwarding headers are not consulted. *)

val header : request -> string -> string option
(** The first value of a header, matched case-insensitively. *)

val headers : request -> string -> string list
(** Every value of a header, matched case-insensitively, in order. *)

val all_headers : request -> (string * string) list
(** Every request header in order. *)

val query : request -> string -> string option
(** The first value of a query parameter. *)

val queries : request -> string -> string list
(** Every value of a query parameter, in order. *)

val cookies : request -> (string * string) list
(** The cookie pairs of every [Cookie] header, in order, as RFC 6265 §4.2.1 sends them:
    pairs separated by [;], each split at its first [=], with surrounding whitespace
    trimmed. A pair without [=] or with an empty name is skipped. Values are not decoded
    in any way: RFC 6265 defines no encoding, and a Rails cookie is URL-safe base64 with
    [--] separators that an application verifies byte for byte. A name sent twice (by
    cookies of different paths) appears twice, the more specific first as browsers order
    them. *)

val cookie : request -> string -> string option
(** The first value of a cookie, matched case-sensitively, from {!cookies}. *)

val path_param : request -> string -> string option
val request_id : request -> string option
val body_limit : request -> int option
val body : request -> body
val idempotency : request -> Idempotency.store option
val field : request -> 'a Field.t -> 'a option

val set_field : request -> 'a Field.t -> 'a -> unit
(** Attaches [value] to [request] under [field]. The field store is shared across
    functional copies of the same request (such as {!with_body} or {!with_path_params})
    so an outer middleware can read metadata set by an inner handler after it returns.
*)

val with_body : request -> body -> request
(** The same request with another body: what an interpreter passes on after reading the
    body itself. *)

val with_path_params : request -> (string * string) list -> request
val with_request_id : request -> string -> request
val with_body_limit : request -> int -> request
val with_idempotency : request -> Idempotency.store -> request
val with_client : request -> string -> request

type stream = (string -> unit Lwt.t) -> unit Lwt.t
(** A body written gradually. The server calls it once with [write], which sends a chunk
    to the client and resolves once the chunk has gone out; the body ends when the
    returned promise resolves. [write] fails once the client has gone, which ends the
    stream. *)

type response = {
  status : status;
  headers : (string * string) list;
  body : string;
  stream : stream option;
}
(** A response. [headers] keeps repeated names, such as several [Set-Cookie] headers,
    and a server interpreter sends each entry as its own header line. The body is
    [body], sent whole, unless [stream] is [Some]: then [body] is empty and the server
    sends what the stream writes, as it writes it. Build one with the functions below
    rather than as a record. *)

val json : ?headers:(string * string) list -> status:[< status ] -> string -> response
(** A JSON response: [headers] followed by [Content-Type: application/json], which
    replaces any content type in [headers]. *)

val html : ?headers:(string * string) list -> status:[< status ] -> string -> response
(** An HTML document or fragment: [headers] followed by
    [Content-Type: text/html; charset=utf-8], which replaces any content type in
    [headers]. *)

val bytes :
  ?headers:(string * string) list ->
  status:[< status ] ->
  content_type:string ->
  string ->
  response
(** A body of any media type, such as an image or a [text/vnd.turbo-stream.html]
    fragment: [headers] followed by [Content-Type: content_type], which replaces any
    content type in [headers]. The body is sent byte for byte. *)

val redirect : ?headers:(string * string) list -> ?status:status -> string -> response
(** [redirect location] answers [status] (default [`Found], [302]) with [headers]
    followed by [Location: location], which replaces any [Location] in [headers], and an
    empty body. [location] is sent as given; a relative reference is allowed (RFC 9110
    §10.2.2). Pass [`See_Other] after a form submission that must not be repeated on
    reload. *)

val empty : ?headers:(string * string) list -> [< status ] -> response
(** A response with no body. *)

type same_site = [ `Strict | `Lax | `None ]

val set_cookie :
  ?path:string ->
  ?domain:string ->
  ?max_age:int ->
  ?http_only:bool ->
  ?secure:bool ->
  ?same_site:same_site ->
  string ->
  string ->
  string * string
(** Build a [("Set-Cookie", ...)] header pair with structured attributes (RFC 6265),
    avoiding hand-concatenated attribute strings. *)

val stream :
  ?headers:(string * string) list ->
  status:[< status ] ->
  content_type:string ->
  stream ->
  response
(** A response whose body is written as it is produced, such as [text/event-stream]:
    [headers] followed by [Content-Type: content_type]. Middleware that needs the whole
    body (an [ETag], compression) leaves it alone. *)

val response_header : response -> string -> string option
(** The first value of a response header, matched case-insensitively. *)

val response_headers : response -> string -> string list
(** Every value of a response header, matched case-insensitively, in order. *)

val add_header : response -> string -> string -> response
(** Appends a header pair without replacing existing headers of the same name. *)

val set_header : response -> string -> string -> response
(** Replaces every existing header of the same name (case-insensitively) with one entry.
*)

val set_body : response -> string -> response
(** Replaces the response body with a buffered string and clears any stream. *)

val with_status : response -> [< status ] -> response
val is_streamed : response -> bool

val read_response_body : response -> string Lwt.t
(** Returns the full response body as a string, collecting chunks when {!is_streamed} is
    [true]. Intended for in-process testing and transports. *)

type handler = request -> response Lwt.t
type middleware = handler -> handler

val test : handler -> request -> response
(** Runs one request through [handler] in-process with [Lwt_main.run]. *)
