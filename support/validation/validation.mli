type error = { field : string; message : string }
type errors = error list
type 'a t = ('a, errors) result

val valid : 'a -> 'a t
val invalid : string -> string -> 'a t
val map : ('a -> 'b) -> 'a t -> 'b t
val apply : ('a -> 'b) t -> 'a t -> 'b t
val map2 : ('a -> 'b -> 'c) -> 'a t -> 'b t -> 'c t
val map3 : ('a -> 'b -> 'c -> 'd) -> 'a t -> 'b t -> 'c t -> 'd t
val all : 'a t list -> 'a list t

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
