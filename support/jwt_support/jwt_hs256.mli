(** Minimal HS256 JSON Web Tokens carrying a subject and an expiry.

    Tokens are [header.payload.signature] with [{"alg":"HS256","typ":"JWT"}], a payload
    of [{"sub": subject, "exp": seconds}], and an HMAC-SHA256 signature over the first
    two parts. No other claims or algorithms are accepted. *)

val issue : now:(unit -> float) -> lifetime:float -> secret:string -> string -> string
(** [issue ~now ~lifetime ~secret subject] expires [lifetime] seconds after [now ()]. *)

val verify : now:(unit -> float) -> secret:string -> string -> string option
(** The subject of a token whose signature matches [secret] and whose expiry is after
    [now ()]; [None] for anything else, including malformed tokens. Signature comparison
    is constant-time. *)
