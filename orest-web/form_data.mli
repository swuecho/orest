(** HTML form bodies: [application/x-www-form-urlencoded] and [multipart/form-data].

    A form is a flat list in document order. A field name may repeat, as it does for a
    group of checkboxes or a Rails array parameter ([user[ids][]=1&user[ids][]=2]), and
    no name is interpreted: building a nested structure from bracketed names is the
    application's convention, not the form's. Both parsers are written here, in the
    core, so they depend on no HTTP server. *)

type file = {
  name : string;  (** The form field's name. *)
  filename : string;
      (** The file name as the browser sent it (browsers send the base name only). A
          file input left empty is sent with [filename = ""] and no data, and is kept as
          such, so the application decides what an empty input means. *)
  content_type : string;
      (** The part's [Content-Type], or [application/octet-stream] when it has none. *)
  data : string;  (** The file's bytes, unmodified. *)
}

type t = { fields : (string * string) list; files : file list }
(** The text fields and the file parts, each in document order. *)

val empty : t

val field : t -> string -> string option
(** The first value for [name] in [form.fields], if present. *)

val fields : t -> string -> string list
(** Every value for [name] in [form.fields], in document order. *)

val file : t -> string -> file option
(** The first uploaded file for [name] with a non-empty [filename], if present. *)

val files : t -> string -> file list
(** Every uploaded file for [name] in [form.files] with a non-empty [filename], in
    document order. *)

val required_field : name:string -> t -> string Validation.t
(** Reads the first value for [name], or fails with a validation error on [name] when
    absent. Composes with {!Validation.Syntax} so independent form errors accumulate. *)

val parse_field : name:string -> 'a Scalar_codec.t -> t -> 'a Validation.t
(** Reads [name] and parses it with a {!Scalar_codec.t}, reporting a missing or invalid
    value on [name]. *)

val parse_optional_field :
  name:string -> 'a Scalar_codec.t -> t -> 'a option Validation.t
(** Like {!parse_field}, returning [Ok None] when [name] is absent. *)

val urlencoded : string
(** ["application/x-www-form-urlencoded"]. *)

val multipart : string
(** ["multipart/form-data"]. *)

val parse_urlencoded : string -> (t, string) result
(** Parses a URL-encoded body (WHATWG URL §5.1): pairs separated by [&], each split at
    its first [=] (a pair without one has an empty value), [+] decoded as a space and
    [%XX] as the byte it names. Empty pairs are skipped. A [%] not followed by two
    hexadecimal digits is an error. The result has no files. *)

val parse_multipart : boundary:string -> string -> (t, string) result
(** Parses a [multipart/form-data] body (RFC 7578) delimited by [boundary], the unquoted
    value of the [Content-Type] parameter (see {!multipart_boundary}). A part whose
    [Content-Disposition] has a [filename] parameter is a {!type:file}, even when the
    filename is empty; every other part is a field whose value is the part's bytes.
    Lines end with CRLF. A preamble before the first delimiter and an epilogue after the
    last are ignored. In a quoted parameter, a backslash escapes a following quote or
    backslash, and is literal before any other byte. A body without a closing delimiter,
    a part without [Content-Disposition: form-data] or without a [name], or a header
    block without its terminating blank line is an error. *)

val multipart_boundary : string -> string option
(** The [boundary] parameter of a [multipart/form-data] [Content-Type] value, unquoted:
    [multipart_boundary "multipart/form-data; boundary=\"a b\""] is [Some "a b"]. [None]
    for another media type or a missing parameter. *)

val encode : ?boundary:string -> t -> string * string
(** [encode form] is the [Content-Type] value and the body a browser would send for
    [form]: URL-encoded when [form] has no files, and multipart otherwise, with every
    field and then every file, each in order. A multipart body is delimited by
    [boundary] (default: generated, and checked not to occur in any part). Parsing the
    body with the matching parser returns [form], except that a CR or LF in a multipart
    name or filename is sent as [%0D] or [%0A], as browsers do. *)
