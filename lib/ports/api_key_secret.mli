(** Minting and hashing machine credentials.

    A generated credential has the shape [osk_<43 base64url chars>]: the [prefix] is a
    short, non-secret slice for display, and [token_hash] is the SHA-256 of the whole
    secret. Because the secret is 256 bits of CSPRNG output, a fast hash is appropriate
    and is what lookups index on; the plaintext is never persisted. *)

type generated = { secret : string; prefix : string; token_hash : string }

type t = {
  generate : unit -> generated;
  hash : string -> string;
  is_key : string -> bool;
      (** Whether a presented credential is shaped like an API key rather than a JWT, so
          authentication can pick the right lookup. *)
}
