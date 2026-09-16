(** Typed request extraction paired with OpenAPI parameter metadata.

    A [Codec] parses one wire value; the decoders below compose those codecs into a
    request's query and header inputs. Path parameters use the same codecs through
    {!val:Route.param}. *)

module Codec = Scalar_codec

type 'a t

val parameters : 'a t -> Api_contract.parameter list

val decode : 'a t -> Dream.request -> ('a, App_error.t) result
(** [decode decoder request] synchronously extracts and validates request metadata.
    Reading a request body and performing authentication remain asynchronous endpoint
    concerns. *)

val decode_lazy : 'a t -> Dream.request -> ('a Lazy.t, App_error.t) result
(** [decode_lazy decoder request] is {!decode} without forcing the decoded value. The
    parameter is still parsed and validated eagerly, so errors are reported before the
    handler runs; only the successful value is deferred. The endpoint compiler uses this
    so that {!no_input} can stand in for any request type. *)

val no_input : 'a. 'a t
(** A polymorphic decoder for endpoints that declare no query or header inputs. Its
    result is never observed; forcing it is a programming error. Endpoint builders use
    it as the default for their [request] argument, so an endpoint without inputs does
    not repeat [Endpoint.no_request]. *)

val succeed : 'a -> 'a t
(** [succeed value] describes a request with no path or query inputs. *)

val required_query : ?description:string -> name:string -> 'a Codec.t -> 'a t
val optional_query : ?description:string -> name:string -> 'a Codec.t -> 'a option t
val repeated_query : ?description:string -> name:string -> 'a Codec.t -> 'a list t
val required_header : ?description:string -> name:string -> 'a Codec.t -> 'a t
val optional_header : ?description:string -> name:string -> 'a Codec.t -> 'a option t
val map : ('a -> 'b) -> 'a t -> 'b t

val default : 'a -> 'a option t -> 'a t
(** [default fallback decoder] supplies [fallback] when [decoder] yields [None]. The
    parameter stays optional in the OpenAPI document. *)

val validate : ('a -> 'b Validation.t) -> 'a t -> 'b t

(** Independent decoders combined with [and+] are all evaluated. Validation errors are
    accumulated in declaration order. *)
module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end
