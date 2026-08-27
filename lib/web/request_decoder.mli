(** Typed request extraction paired with OpenAPI parameter metadata. *)

type 'a t

val parameters : 'a t -> Api_contract.parameter list
val decode : 'a t -> Dream.request -> ('a, App_error.t) result Lwt.t

val succeed : 'a -> 'a t
(** [succeed value] describes a request with no path or query inputs. *)

val path :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a t

val optional_query :
  ?description:string -> name:string -> schema:Yojson.Safe.t -> unit -> string option t

val validate : ('a -> 'b Validation.t) -> 'a t -> 'b t

module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end
