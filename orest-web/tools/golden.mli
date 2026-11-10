(** A generated text and its committed copy: print it, write it, or check the copy.

    Every index a tool derives from the contract is used the same four ways, so the
    behaviour and the command-line options are written once here. *)

type target =
  | Print  (** Write the text to standard output. *)
  | Output of string  (** Write the text to a file, silently. *)
  | Check of string  (** Fail if the file is not the current committed text. *)
  | Update of string  (** Write the current committed text to the file. *)

val options : unit -> (Arg.key * Arg.spec * Arg.doc) list * (unit -> target)
(** The [--output], [--check], and [--update] options, and the target they selected once
    the arguments are parsed. With none given the target is {!Print}. *)

val run :
  name:string ->
  summary:string ->
  ?regenerate:string ->
  ?explain:(committed:string -> current:string -> unit) ->
  committed:(unit -> string) ->
  shown:(unit -> string) ->
  target ->
  int
(** [run ~name ~summary ~committed ~shown target] is the process exit status.
    [committed] is the text a {!Check} compares and an {!Update} writes; [shown] is the
    text printed or written to an {!Output}, which may carry detail the committed copy
    leaves out, such as source locations. [name] and [summary] label the messages, and
    [regenerate] is the command a stale check tells the reader to run. [explain] is
    called after a stale check's message, with the file's text and the current one, to
    print how they differ. *)
