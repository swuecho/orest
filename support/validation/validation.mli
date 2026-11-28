type error = { field : string; message : string }
type errors = error list
type 'a t = ('a, errors) result

val valid : 'a -> 'a t
val invalid : string -> string -> 'a t
val require_any : field:string -> bool list -> unit t

val string :
  ?trim:bool -> field:string -> ((string -> bool) * string) list -> string -> string t

val optional : ('a -> 'b t) -> 'a option -> 'b option t

val nonempty : string -> bool
(** Reusable predicates for string validation. These inspect the value passed to them;
    use [string]'s [trim] argument to choose whether that value is trimmed. *)

val minimum_length : int -> string -> bool
val maximum_length : int -> string -> bool

val parsed : field:string -> ('a -> ('b, string) result) -> 'a -> 'b t
(** [parsed ~field parse value] lifts a parser with string errors into a validation
    result for [field]. *)

val optional_parsed :
  field:string -> ('a -> ('b, string) result) -> 'a option -> 'b option t

val parsed_list : field:string -> ('a -> ('b, string) result) -> 'a list -> 'b list t

val traverse : ('a -> ('b, 'e) result) -> 'a list -> ('b list, 'e) result
(** [traverse f values] applies [f] to each element in order and collects the results.
    It stops at the first [Error] and returns it unchanged; an empty list is [Ok []].
    The error type is unconstrained so the same helper serves validation, request
    parameter, and stored-value decoding. *)

(** Independent validations combined with [and+] are all evaluated, and their errors
    accumulate in declaration order. The standard library's [Result.Syntax] stops at the
    first error instead. *)
module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end
