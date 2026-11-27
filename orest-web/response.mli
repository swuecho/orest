(** Successful and documented responses.

    A success response is one value built by {!json}, {!no_content}, or {!http}: for a
    JSON success the codec travels with its status, description, and emitted headers, so
    a builder has a single success-response argument. {!documented} builds the
    metadata-only responses used in error catalogues. *)

type t = Api_contract.response
(** A documented response: status, description, schema, and static header metadata. *)

type 'output header
(** A response header emitted at runtime and documented in OpenAPI. Build one with
    {!val:header}. *)

type ('output, 'wire) success
(** A success response: a JSON body, an empty [204], or a response the handler builds
    whole. Build one with {!json}, {!no_content}, or {!http}. A server renders the
    ['output] a handler returns; a client receives the ['wire] value its codec decodes.
*)

val json :
  ?status:Http.status ->
  ?headers:'output header list ->
  ?description:string ->
  ('output, 'wire) Api_codec.Response.t ->
  ('output, 'wire) success
(** [description] defaults to the codec's registered OpenAPI component name, or
    ["Successful response"] when it has none. [headers] are emitted on every success and
    documented. [status] must not be [204] or [205]; build those with {!no_content}. *)

val no_content : ?headers:unit header list -> unit -> (unit, unit) success
(** [no_content ()] is a [204] success with no body. [headers] are emitted and
    documented. This is the only bodyless success, so a [204] endpoint passes a response
    like every other endpoint rather than picking a separate builder. *)

val http :
  ?description:string ->
  media_types:string list ->
  unit ->
  (Http.response, string) success
(** A response the handler builds whole: it returns the complete {!Http.response}, with
    any status, headers, and body, and the server sends it unchanged. This is the
    success of an action that chooses its answer at runtime, such as a form handler that
    renders HTML on a validation failure and redirects on success, or answers a
    turbo-stream to a fetch.

    The contract documents it as the [default] response, with a string schema under each
    of [media_types] (such as [["text/html"; "text/vnd.turbo-stream.html"]]), since
    neither the status nor the body shape is known before the handler runs.
    [description] defaults to ["Response rendered by the handler"]. A client decodes a
    [2xx] body as the string it carries; another status remains a client error, as for
    every other success. Raises [Invalid_argument] if [media_types] is empty. *)

val events :
  ?keep_alive:float option ->
  ?description:string ->
  ('a, 'wire) Api_codec.Response.t ->
  ('a Sse.t, 'wire Sse.event list) success
(** A stream of Server-Sent Events: the handler returns an {!Sse.t}, and each event's
    data is encoded with [codec] as JSON, one event at a time, as the producer sends it.
    The response is [200] [text/event-stream] with [Cache-Control: no-cache].

    [keep_alive] (default [Some 15.]) is how many seconds of silence pass before a
    comment line is sent to keep proxies and load balancers from closing an idle
    connection; [None] sends none. The contract documents the [200] under
    [text/event-stream] with the schema of one event's data. A client reads the whole
    stream as a list of events, each decoded with [codec]. *)

val contramap : ('a -> 'output) -> ('output, 'wire) success -> ('a, 'wire) success
(** [contramap f response] adapts a server handler's return value before rendering,
    preserving the documented contract and the client's decoded wire type. *)

val header :
  ?description:string ->
  ?schema:Yojson.Safe.t ->
  name:string ->
  value:('output -> string) ->
  unit ->
  'output header
(** A header whose [value] is computed from the endpoint's output. A fixed value is
    [value:(fun _ -> "...")], so there is one header constructor rather than a fixed and
    a derived pair. The optional [schema] defaults to a string. *)

val documented :
  ?headers:Api_contract.response_header list ->
  ?schema:Yojson.Safe.t ->
  ?media_types:string list ->
  status:string ->
  description:string ->
  unit ->
  t
(** A metadata-only response for an error catalogue, with static [headers]. [schema] is
    documented under each of [media_types] (default
    {!Openapi.Api_contract.json_media_types}). *)

module Internal : sig
  val render : ('output, 'wire) success -> 'output -> Http.response
  (** The HTTP response for a handler's output. *)

  val document : ('output, 'wire) success -> t
  (** The success response as documented in the contract. *)

  val decode : ('output, 'wire) success -> string -> ('wire, string) result
  (** A client's half of {!render}: the wire value a success body carries. A [204]
      decodes to [()] without reading its body. *)
end
