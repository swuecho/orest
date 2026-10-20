(** Transport-neutral HTTP requests and responses.

    The core decodes, authenticates, and answers endpoints over these values only, so it
    depends on no HTTP server. A server interpreter converts its own request into a
    {!type-request} and the returned {!type-response} back; the Dream one is
    [Orest_web_runtime.Dream_adapter]. A test builds a request directly with
    {!val:request}. *)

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

type request

val request :
  ?headers:(string * string) list ->
  ?query:(string * string) list ->
  ?path_params:(string * string) list ->
  ?request_id:string ->
  ?body_limit:int ->
  ?body:body ->
  unit ->
  request
(** [path_params] are the values a router matched for the route's parameters.
    [request_id] correlates log lines with the response. [body_limit] overrides the JSON
    body limit for this request; without it the endpoint's own limit or the default
    applies. [body] defaults to an empty body. *)

val header : request -> string -> string option
(** The first value of a header, matched case-insensitively. *)

val query : request -> string -> string option
(** The first value of a query parameter. *)

val queries : request -> string -> string list
(** Every value of a query parameter, in order. *)

val path_param : request -> string -> string option
val request_id : request -> string option
val body_limit : request -> int option
val body : request -> body

type response = { status : status; headers : (string * string) list; body : string }

val json : ?headers:(string * string) list -> status:[< status ] -> string -> response
(** A JSON response: [headers] followed by [Content-Type: application/json], which
    replaces any content type in [headers]. *)

val empty : ?headers:(string * string) list -> [< status ] -> response
(** A response with no body. *)
