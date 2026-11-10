(** The framework's error codes as a table: each code's status, scope, and the
    constructors that produce it, read back from {!Orest_web.Error_policy}. *)

val index : unit -> (string * int, string) result
(** The table and its number of codes. [Error] explains how the enumerated constructors
    no longer cover the framework's codes. *)
