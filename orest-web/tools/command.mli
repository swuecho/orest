(** Subcommands of one executable: a name, a one-line summary, and a function from the
    command's own arguments to the process exit status.

    The contract tools and a repository's own checks are both lists of these, so they
    share one dispatcher, one usage message, and one exit-status convention: [0] on
    success, [1] when a check fails, [2] for a usage error. *)

type t = string * string * (string list -> int)

val dispatch : ?argv:string array -> t list -> int
(** Runs the command named by the first argument of [argv] (default [Sys.argv]) with the
    arguments after it. With no command, or an unknown one, prints the list and returns
    [2]. *)

val with_options :
  ?anonymous:(string -> unit) ->
  string ->
  (Arg.key * Arg.spec * Arg.doc) list ->
  string list ->
  (unit -> int) ->
  int
(** [with_options name options arguments run] parses a command's arguments and then
    calls [run]. A bad option prints the reason and returns [2] without calling [run];
    [--help] prints the options and returns [0]. A positional argument is an error
    unless [anonymous] accepts it. *)

val all : (unit -> int) list -> int
(** Runs every step, so one invocation reports everything that is wrong, and returns the
    worst exit status. *)
