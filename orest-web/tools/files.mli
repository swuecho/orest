(** File reading, writing, and source scanning shared by the contract tools. *)

val read_file : string -> string
val write_file : string -> string -> unit

val find_substring_from : string -> string -> int -> int option
(** [find_substring_from haystack needle from] is the index of the first [needle] at or
    after [from]. *)

val source_files : string -> string list
(** Every [.ml] file under a directory, skipping build output, hidden directories, and
    [test] directories. *)
