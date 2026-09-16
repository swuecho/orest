(** Successful and documented responses.

    A success response is one value built by {!json}: the codec travels with its status,
    description, and emitted headers, so a builder has a single success-response
    argument. {!documented} builds the metadata-only responses used in error catalogues.
*)

type t = Api_contract.response
(** A documented response: status, description, schema, and static header metadata. *)

type 'output json_response
(** A success response: a codec plus its status, description, and emitted headers. Build
    one with {!json}. *)

type 'output header
(** A response header emitted at runtime and documented in OpenAPI. Build one with
    {!val:header}. *)

val json :
  ?status:Dream.status ->
  ?headers:'output header list ->
  ?description:string ->
  'output Api_codec.Response.t ->
  'output json_response
(** [description] defaults to the codec's registered OpenAPI component name, or
    ["Successful response"] when it has none. [headers] are emitted on every success and
    documented. *)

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
