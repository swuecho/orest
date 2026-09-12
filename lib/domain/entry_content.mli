type t
(** An immutable content snapshot together with the SHA-256 hash used to detect no-op
    saves. *)

val of_string : string -> t
(** Total constructor used when content is already trusted, such as when decoding a
    stored row. *)

val parse : string -> (t, string) result
(** Rejects blank content and content above the size limit. *)

val to_string : t -> string
val hash : t -> string
val equal : t -> t -> bool
