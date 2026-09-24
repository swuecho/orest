(** Successful and documented responses.

    A success response is one value built by {!json} or {!no_content}: for a JSON
    success the codec travels with its status, description, and emitted headers, so a
    builder has a single success-response argument. {!documented} builds the
    metadata-only responses used in error catalogues. *)

type t = Api_contract.response
(** A documented response: status, description, schema, and static header metadata. *)

type 'output json_response
(** A JSON success response: a codec plus its status, description, and emitted headers.
    Built by {!json}. *)

type 'output header
(** A response header emitted at runtime and documented in OpenAPI. Build one with
    {!val:header}. *)

type 'output success = private
  | Json : 'output json_response -> 'output success
  | No_content : unit header list -> unit success
      (** A success response: either a JSON body or an empty [204]. Build one with
          {!json} or {!no_content}; the constructors are private so those smart
          constructors stay the only way to build one, while the compiler can still
          pattern match to render it. *)

val json :
  ?status:Dream.status ->
  ?headers:'output header list ->
  ?description:string ->
  'output Api_codec.Response.t ->
  'output success
(** [description] defaults to the codec's registered OpenAPI component name, or
    ["Successful response"] when it has none. [headers] are emitted on every success and
    documented. [status] must not be [204] or [205]; build those with {!no_content}. *)

val no_content : ?headers:unit header list -> unit -> unit success
(** [no_content ()] is a [204] success with no body. [headers] are emitted and
    documented. This is the only bodyless success, so a [204] endpoint passes a response
    like every other endpoint rather than picking a separate builder. *)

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
  status:string ->
  description:string ->
  unit ->
  t
(** A metadata-only response for an error catalogue, with static [headers]. *)

module Internal : sig
  val codec : 'output json_response -> 'output Api_codec.Response.t
  val status : 'output json_response -> Dream.status
  val headers : 'output json_response -> 'output header list
  val document_header : 'output header -> Api_contract.response_header
  val emit_headers : 'output header list -> 'output -> (string * string) list
  val documented_json_response : 'output json_response -> t
end
