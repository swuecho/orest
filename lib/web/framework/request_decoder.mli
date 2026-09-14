(** Typed request extraction paired with OpenAPI parameter metadata. *)

type 'a t

val parameters : 'a t -> Api_contract.parameter list

val decode : 'a t -> Dream.request -> ('a, App_error.t) result
(** [decode decoder request] synchronously extracts and validates request metadata.
    Reading a request body and performing authentication remain asynchronous endpoint
    concerns. *)

val succeed : 'a -> 'a t
(** [succeed value] describes a request with no path or query inputs. *)

val parameter : 'a Parameter.t -> 'a t

(** {2 Single-parameter decoders}

    Shortcuts for [parameter (Parameter.optional_query ...)] and friends. *)

val required_query : ?description:string -> name:string -> 'a Parameter.Codec.t -> 'a t

val optional_query :
  ?description:string -> name:string -> 'a Parameter.Codec.t -> 'a option t

val repeated_query :
  ?description:string -> name:string -> 'a Parameter.Codec.t -> 'a list t

val required_header : ?description:string -> name:string -> 'a Parameter.Codec.t -> 'a t

val optional_header :
  ?description:string -> name:string -> 'a Parameter.Codec.t -> 'a option t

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
