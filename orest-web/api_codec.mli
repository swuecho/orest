(** JSON conversion, domain validation, and OpenAPI schema kept in one typed value. *)

module Request : sig
  type ('wire, 'domain) t
  (** A request-body codec. Every constructor except {!optional} and {!no_body} builds a
      codec for a body the request must carry. *)

  type 'domain presence =
    | Required  (** A request without a body is rejected. *)
    | Optional of 'domain  (** A request without a body yields this value. *)
    | Ignored of 'domain
        (** The body is never read and not documented; the handler receives this value.
        *)

  val make :
    decode:(Yojson.Safe.t -> ('wire, string) result) ->
    validate:('wire -> 'domain Validation.t) ->
    schema:Yojson.Safe.t ->
    ('wire, 'domain) t

  val identity :
    decode:(Yojson.Safe.t -> ('value, string) result) ->
    schema:Yojson.Safe.t ->
    ('value, 'value) t

  module type Json = sig
    type t

    val of_yojson : Yojson.Safe.t -> (t, string) result
    val openapi_schema : Yojson.Safe.t
  end

  val of_module :
    (module Json with type t = 'wire) ->
    validate:('wire -> 'domain Validation.t) ->
    ('wire, 'domain) t
  (** Bundle a DTO module's decoder and schema; domain validation stays explicit. Use
      [~validate:Validation.valid] when no conversion is required. *)

  val optional : ('wire, 'domain) t -> ('wire option, 'domain option) t
  (** Accepts a request with no body ([None]) as well as one that carries a valid body
      ([Some]). The body is documented with [required: false]. Raises [Invalid_argument]
      when applied to {!no_body}. *)

  val no_body : (unit, unit) t
  (** A body that is never read: the handler receives [()] and the operation documents
      no request body, as for a [POST] that only triggers an action. *)

  val decode : ('wire, 'domain) t -> Yojson.Safe.t -> ('wire, string) result
  val validate : ('wire, 'domain) t -> 'wire -> 'domain Validation.t
  val schema : ('wire, 'domain) t -> Yojson.Safe.t
  val presence : ('wire, 'domain) t -> 'domain presence

  val check_fields : (string * Yojson.Safe.t * Yojson.Safe.t) list -> unit Validation.t
  (** Used by derived request codecs to check declared field constraints before domain
      validation. Each entry is a wire field name, constraint schema, and value.
      Independent field errors accumulate. Values are not normalized. *)
end

module Response : sig
  type 'domain t

  val make : encode:('domain -> Yojson.Safe.t) -> schema:Yojson.Safe.t -> 'domain t

  module type Json = sig
    type t

    val to_yojson : t -> Yojson.Safe.t
    val openapi_schema : Yojson.Safe.t
  end

  val of_module : (module Json with type t = 'wire) -> 'wire t
  (** Construct a codec from a DTO module exposing its encoder and schema. *)

  val contramap : ('domain -> 'wire) -> 'wire t -> 'domain t
  (** Adapt domain values before encoding, preserving the wire schema unchanged.
      Composes with [list] and [wrap]. *)

  val encode : 'domain t -> 'domain -> Yojson.Safe.t
  val schema : 'domain t -> Yojson.Safe.t
  val list : 'domain t -> 'domain list t
  val string : string t

  val wrap : ?component:string -> key:string -> 'domain t -> 'domain t
  (** [wrap ~key codec] encodes as the single-key object [{key: codec}], the envelope
      shape of [{"user": ...}] or [{"comments": [...]}], with the matching object schema
      registered as [component] when given. *)
end
