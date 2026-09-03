(** Argon2id password hashing in the PHC string format ([$argon2id$v=19$...]). *)

val hash : string -> string
(** Hashes with t=3, m=64 MiB, p=1. Raises [Failure] if the underlying library fails,
    which indicates a broken runtime rather than bad input. *)

val verify : password:string -> string -> bool
(** [verify ~password encoded] is [false] for a mismatch and for a malformed [encoded].
*)
