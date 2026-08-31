(** The asynchronous, fallible computation used at application boundaries. *)

type 'a t = ('a, App_error.t) result Lwt.t

val return : 'a -> 'a t
val fail : App_error.t -> 'a t
val of_result : ('a, App_error.t) result -> 'a t
val map : ('a -> 'b) -> 'a t -> 'b t
val map_error : (App_error.t -> App_error.t) -> 'a t -> 'a t
val bind : 'a t -> ('a -> 'b t) -> 'b t
val both : 'a t -> 'b t -> ('a * 'b) t

module Syntax : sig
  val ( let* ) : 'a t -> ('a -> 'b t) -> 'b t
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and* ) : 'a t -> 'b t -> ('a * 'b) t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end
