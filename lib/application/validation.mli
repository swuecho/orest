type error = App_error.validation_error = { field : string; message : string }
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
  ?trim:bool ->
  field:string ->
  ((string -> bool) * string) list ->
  string ->
  string t

val optional : ('a -> 'b t) -> 'a option -> 'b option t
