(** Typed HTML form bodies, decoded for a server and encoded for a client.

    Mirrors {!Request_decoder} for [application/x-www-form-urlencoded] and
    [multipart/form-data] bodies: one applicative declaration owns field parsing,
    accumulating [422] validation, client encoding, and OpenAPI schema generation.

    [('r, 'a) t] decodes a {!Form_data.t} into an ['a Validation.t] and encodes an ['r]
    back into a {!Form_data.t}. Use {!to_request_codec} (or [[@@deriving form_codec]])
    to turn a [('a, 'a) t] into an {!Api_codec.Request.t}. *)

type ('r, 'a) t

val decode : ('r, 'a) t -> Form_data.t -> 'a Validation.t
(** Extract and validate the form's fields and files, accumulating independent field
    errors in declaration order. *)

val encode : ('r, 'a) t -> 'r -> Form_data.t
(** Encode a value into its form fields and files in declaration order. *)

val schema : ?component:string -> ('r, 'a) t -> Yojson.Safe.t
(** Derive the OpenAPI object schema for the form, including required fields and
    [contentMediaType] on file fields. *)

val to_request_codec : ?component:string -> ('a, 'a) t -> ('a, 'a) Api_codec.Request.t
(** Build an {!Api_codec.Request.t} for HTML forms from a bidirectional decoder. Missing
    or invalid fields are answered as [422] validation errors rather than [400]
    malformed bodies. *)

val succeed : 'a -> ('r, 'a) t
(** [succeed value] decodes to [value] and encodes an empty form. *)

val required_field :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a, 'a) t

val optional_field :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a option, 'a option) t

val repeated_field :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a list, 'a list) t

val required_file :
  ?description:string ->
  ?content_media_type:string ->
  string ->
  (Form_data.file, Form_data.file) t

val optional_file :
  ?description:string ->
  ?content_media_type:string ->
  string ->
  (Form_data.file option, Form_data.file option) t

val repeated_file :
  ?description:string ->
  ?content_media_type:string ->
  string ->
  (Form_data.file list, Form_data.file list) t

val default : 'a -> ('a option, 'a option) t -> ('a, 'a) t
(** [default fallback decoder] supplies [fallback] when [decoder] yields [None]. The
    field stays optional in the OpenAPI schema, and every value is encoded. *)

val field : ('r -> 'a) -> ('a, 'b) t -> ('r, 'b) t
(** [field get decoder] encodes an ['r] by encoding [get r]: the getter of the record
    field [decoder] fills. Decoding is unchanged. *)

val validate : ('a -> 'b Validation.t) -> ('r, 'a) t -> ('r, 'b) t
(** [validate check decoder] refines the decoded value; encoding is unchanged. *)

(** Independent decoders combined with [and+] are all evaluated. Validation errors are
    accumulated in declaration order. Encoding concatenates fields and files. *)
module Syntax : sig
  val ( let+ ) : ('r, 'a) t -> ('a -> 'b) -> ('r, 'b) t
  val ( and+ ) : ('r, 'a) t -> ('r, 'b) t -> ('r, 'a * 'b) t
end
