(** Applicative loading of process configuration from environment variables.

    A specification names each variable, its default, and its parser. Loading applies
    every parser and reports all failures together, so a misconfigured process lists
    every offending variable at once instead of stopping at the first:

    {[
    let settings =
      let open Env_config.Syntax in
      let+ port = Env_config.variable "PORT" ~default:"8080" Env_config.Parse.port
      and+ interface = Env_config.string "INTERFACE" ~default:"0.0.0.0" in
      { port; interface } Env_config.load settings Sys.getenv_opt
    ]} *)

type error = { variable : string; message : string }
type lookup = string -> string option

type 'a t
(** A specification that yields an ['a] once every variable it names has parsed. *)

val variable : string -> default:string -> (string -> ('a, string) result) -> 'a t
(** [variable name ~default parse] reads [name], falling back to [default] when it is
    unset, and parses the value. The default is parsed too, so an invalid default is
    reported like any other value. *)

val required : string -> (string -> ('a, string) result) -> 'a t
(** [required name parse] reads [name] and fails with ["is required"] when it is unset.
*)

val string : string -> default:string -> string t
(** [string name ~default] reads [name] verbatim. *)

val return : 'a -> 'a t
val map : ('a -> 'b) -> 'a t -> 'b t

val both : 'a t -> 'b t -> ('a * 'b) t
(** Errors from both sides are reported, left before right. *)

val load : 'a t -> lookup -> ('a, error list) result
(** Errors are listed in specification order. *)

val error_message : error -> string
(** ["VARIABLE message"], suitable for one line of startup diagnostics. *)

module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end

(** Parsers for common variable shapes. *)
module Parse : sig
  val int : string -> (int, string) result
  val positive_int : string -> (int, string) result
  val positive_float : string -> (float, string) result
  val port : string -> (int, string) result

  val bool : string -> (bool, string) result
  (** Accepts [true]/[false], [yes]/[no], [1]/[0], case-insensitively. *)

  val comma_separated : string -> (string list, string) result
  (** Splits on commas, trimming whitespace and dropping empty items, so ["a, b,,c"] is
      [["a"; "b"; "c"]]. *)
end
