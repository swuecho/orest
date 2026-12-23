(** JSON conversion, domain validation, and OpenAPI schema kept in one typed value, in
    both directions.

    A server decodes a request body and encodes a response; a client does the reverse.
    Each side works at the type it actually holds, so neither direction needs an inverse
    that does not exist: a request codec encodes the ['wire] value a client builds and
    validates it into the ['domain] value a handler receives, and a response codec
    encodes the ['domain] value a handler returns and decodes the ['wire] value a client
    receives. *)

module Request : sig
  type ('wire, 'domain) t
  (** A request-body codec. Every constructor except {!optional} and {!no_body} builds a
      codec for a body the request must carry. A codec reads one media: JSON ({!make})
      or an HTML form ({!form}). *)

  (** A request body parsed from its media, before the codec decodes it. *)
  type payload =
    | Json of Yojson.Safe.t  (** An [application/json] body. *)
    | Form of Form_data.t
        (** An [application/x-www-form-urlencoded] or [multipart/form-data] body. *)

  type media = [ `Json | `Form ]

  type 'domain presence =
    | Required  (** A request without a body is rejected. *)
    | Optional of 'domain  (** A request without a body yields this value. *)
    | Ignored of 'domain
        (** The body is never read and not documented; the handler receives this value.
        *)

  val make :
    decode:(Yojson.Safe.t -> ('wire, string) result) ->
    encode:('wire -> Yojson.Safe.t) ->
    validate:('wire -> 'domain Validation.t) ->
    schema:Yojson.Safe.t ->
    ('wire, 'domain) t
  (** A JSON body. [decode] and [encode] are the two directions of the wire form;
      [encode] is a right inverse of [decode] on every value [decode] produces.

      A [decode] error is answered as a malformed body with [decode]'s own message. The
      exception is a decoder derived by [ppx_deriving_yojson], which reports only an
      OCaml path: the body is then checked against [schema], and the answer names each
      field and what is wrong with it. *)

  val form :
    decode:(Form_data.t -> ('wire, string) result) ->
    encode:('wire -> Form_data.t) ->
    validate:('wire -> 'domain Validation.t) ->
    schema:Yojson.Safe.t ->
    ('wire, 'domain) t
  (** An HTML form body, accepted as [application/x-www-form-urlencoded] or
      [multipart/form-data] and documented under both with [schema] (describe a file
      field as a string with [contentMediaType]). [decode] reads the ordered fields and
      files, and [encode] builds the form a client sends: URL-encoded when it has no
      files, multipart otherwise. As for {!make}, [encode] is a right inverse of
      [decode]. A [decode] failure is answered as a malformed body. *)

  val form_validated :
    decode:(Form_data.t -> 'domain Validation.t) ->
    encode:('domain -> Form_data.t) ->
    schema:Yojson.Safe.t ->
    ('domain, 'domain) t
  (** An HTML form body whose field decoding reports [422] validation errors rather than
      [400] malformed bodies. Used by {!Form_decoder.to_request_codec}. *)

  val and_then :
    ('domain -> 'next Validation.t) -> ('wire, 'domain) t -> ('wire, 'next) t
  (** [and_then check codec] runs [check] on each value [codec] validates, after
      [codec]'s own validation succeeds: a rule that spans fields, or a conversion into
      an application type. The wire form, its schema, and its encoding are unchanged.
      Apply it to a required body, before {!optional}; raises [Invalid_argument] on an
      optional codec or {!no_body}, whose value for a missing body [check] would not
      see. *)

  val optional : ('wire, 'domain) t -> ('wire option, 'domain option) t
  (** Accepts a request with no body ([None]) as well as one that carries a valid body
      ([Some]). The body is documented with [required: false]. Raises [Invalid_argument]
      when applied to {!no_body}. *)

  val no_body : (unit, unit) t
  (** A body that is never read: the handler receives [()] and the operation documents
      no request body, as for a [POST] that only triggers an action. *)

  val decode : ('wire, 'domain) t -> payload -> ('wire, string) result
  (** A payload of the other media is an [Error]. *)

  val encode : ('wire, 'domain) t -> 'wire -> payload option
  (** The body a client sends for [wire], or [None] when it sends none: always for
      {!no_body}, and for [None] under {!optional}. *)

  val media : ('wire, 'domain) t -> media
  (** The media the codec reads. {!no_body} reports [`Json]; its body is never read. *)

  val media_types : ('wire, 'domain) t -> string list
  (** The [Content-Type]s a request may carry the body in, as documented:
      [["application/json"]] for {!make}, the two form media types for {!form}, and none
      for {!no_body}. *)

  val validate : ('wire, 'domain) t -> 'wire -> 'domain Validation.t

  val decode_and_validate :
    ('wire, 'domain) t ->
    payload ->
    ( 'domain,
      [ `Malformed of Request_error.malformed | `Invalid of Validation.error list ] )
    result
  (** Decode and validate a parsed payload in one step, distinguishing structural
      malformed-body errors ([400]) from accumulating field validation errors ([422]).
  *)

  val schema : ('wire, 'domain) t -> Yojson.Safe.t
  val presence : ('wire, 'domain) t -> 'domain presence

  val check_fields : (string * Yojson.Safe.t * Yojson.Safe.t) list -> unit Validation.t
  (** Used by derived request codecs to check declared field constraints before domain
      validation. Each entry is a wire field name, constraint schema, and value.
      Independent field errors accumulate. Values are not normalized. *)
end

module Response : sig
  type ('domain, 'wire) t
  (** A response codec: a server encodes a ['domain] value, and a client decodes the
      ['wire] value it describes. *)

  val make :
    encode:('wire -> Yojson.Safe.t) ->
    decode:(Yojson.Safe.t -> ('wire, string) result) ->
    schema:Yojson.Safe.t ->
    ('wire, 'wire) t
  (** [decode] is a left inverse of [encode]: [decode (encode w) = Ok w]. *)

  val contramap : ('domain -> 'mid) -> ('mid, 'wire) t -> ('domain, 'wire) t
  (** Adapt domain values before encoding, preserving the wire type and schema. A client
      still decodes the wire value, so no inverse of the adaptation is needed. Composes
      with [list] and [wrap]. *)

  val encode : ('domain, 'wire) t -> 'domain -> Yojson.Safe.t
  val decode : ('domain, 'wire) t -> Yojson.Safe.t -> ('wire, string) result
  val schema : ('domain, 'wire) t -> Yojson.Safe.t
  val list : ('domain, 'wire) t -> ('domain list, 'wire list) t
  val string : (string, string) t

  type 'a page = { items : 'a list; next_cursor : string option }
  (** One page of a cursor-paginated list; see {!Page}. *)

  val page : ?component:string -> ('domain, 'wire) t -> ('domain page, 'wire page) t
  (** [page codec] encodes [{"items": [...], "next_cursor": "..." | null}], each item
      with [codec], registered as [component] when given. *)

  val wrap : ?component:string -> key:string -> ('domain, 'wire) t -> ('domain, 'wire) t
  (** [wrap ~key codec] encodes as the single-key object [{key: codec}], the envelope
      shape of [{"user": ...}] or [{"comments": [...]}], with the matching object schema
      registered as [component] when given. *)
end
