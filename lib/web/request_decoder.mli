(** Typed request extraction paired with OpenAPI parameter metadata. *)

type 'a t

val parameters : 'a t -> Api_contract.parameter list

val decode : 'a t -> Dream.request -> ('a, App_error.t) result
(** [decode decoder request] synchronously extracts and validates request metadata.
    Reading a request body and performing authentication remain asynchronous endpoint
    concerns. *)

val succeed : 'a -> 'a t
(** [succeed value] describes a request with no path or query inputs. *)

val path :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a t

val required_query :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a t

val optional_query :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a option t

val repeated_query :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a list t

val required_header :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a t

val optional_header :
  ?description:string ->
  name:string ->
  schema:Yojson.Safe.t ->
  (string -> ('a, string) result) ->
  'a option t

val map : ('a -> 'b) -> 'a t -> 'b t
val map_result : field:string -> ('a -> ('b, string) result) -> 'a t -> 'b t
val validate : ('a -> 'b Validation.t) -> 'a t -> 'b t
val string : string -> (string, string) result
val nonempty_string : string -> (string, string) result
val int32 : string -> (int32, string) result
val int64 : string -> (int64, string) result

(** Independent decoders combined with [and+] are all evaluated. Validation errors are
    accumulated in declaration order. *)
module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end
