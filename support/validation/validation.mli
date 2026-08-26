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

val optional_int32 :
  field:string ->
  default:int32 ->
  minimum:int32 ->
  maximum:int32 ->
  string option ->
  int32 t
