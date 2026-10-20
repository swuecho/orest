(** Typed query and header inputs, decoded for a server and encoded for a client.

    A {!Scalar_codec} parses and prints one wire value; the decoders below compose those
    codecs into a request's query and header inputs. A route carries a decoder with
    {!Route.( /? )}, so the decoded value becomes a handler argument after the path
    parameters, and the OpenAPI parameters come from the same value.

    [('r, 'a) t] decodes a request into an ['a] and encodes an ['r] back into query and
    header values. A route needs [('a, 'a) t]. Every primitive decoder has that shape; a
    record built with [let+ … and+] keeps it by giving each field its getter with
    {!field}:

    {[
    let+ kind = optional_query ~name:"kind" kind_codec |> field (fun p -> p.kind)
    and+ tag = optional_query ~name:"tag" tag_codec |> field (fun p -> p.tag) in
    { kind; tag }
    ]} *)

type ('r, 'a) t
type location = [ `Query | `Header ]

val parameters : ('r, 'a) t -> Api_contract.parameter list

val decode : ('r, 'a) t -> Http.request -> ('a, App_error.t) result
(** [decode decoder request] extracts and validates the request's query and header
    inputs. Reading a body and authenticating remain endpoint concerns. *)

val encode : ('r, 'a) t -> 'r -> (location * string * string) list
(** [encode decoder value] is every query and header value [value] puts on the wire, in
    declaration order, each printed by its codec. Decoding the result gives [value] back
    when every field's getter reads the field its decoder fills; a getter attached to a
    different field of the same type is not a type error, so a multi-field decoder needs
    a round-trip test. *)

val succeed : 'a -> ('r, 'a) t
(** [succeed value] decodes to [value] and encodes nothing. *)

val required_query :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a, 'a) t

val optional_query :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a option, 'a option) t

val repeated_query :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a list, 'a list) t

val required_header :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a, 'a) t

val optional_header :
  ?description:string -> name:string -> 'a Scalar_codec.t -> ('a option, 'a option) t

val default : 'a -> ('a option, 'a option) t -> ('a, 'a) t
(** [default fallback decoder] supplies [fallback] when [decoder] yields [None]. The
    parameter stays optional in the OpenAPI document, and every value is encoded,
    [fallback] included. *)

val field : ('r -> 'a) -> ('a, 'b) t -> ('r, 'b) t
(** [field get decoder] encodes an ['r] by encoding [get r]: the getter of the record
    field [decoder] fills. Decoding is unchanged. *)

val validate : ('a -> 'b Validation.t) -> ('r, 'a) t -> ('r, 'b) t
(** [validate check decoder] refines the decoded value; encoding is unchanged, so a
    route-ready decoder needs a {!field} getter back to the validated value. *)

(** Independent decoders combined with [and+] are all evaluated. Validation errors are
    accumulated in declaration order. Encoding concatenates both sides. *)
module Syntax : sig
  val ( let+ ) : ('r, 'a) t -> ('a -> 'b) -> ('r, 'b) t
  val ( and+ ) : ('r, 'a) t -> ('r, 'b) t -> ('r, 'a * 'b) t
end
