(** Cross-origin policy and middleware.

    A policy beyond the allowed origins: which methods and request headers browsers may
    send, which response headers they may read, whether credentials are allowed, and how
    long a preflight answer may be cached. The wildcard origin form drops credentials so
    the response stays valid. *)

type t = {
  allow_methods : string list;
  allow_headers : string list;
  expose_headers : string list;
  allow_credentials : bool;
  max_age_seconds : int;
}

val default : t
(** The framework's methods and request headers (including [Idempotency-Key]),
    [Idempotent-Replayed], [X-Request-Id], and [X-Trace-Id] exposed, credentials
    allowed, and a one-day preflight cache. Change a field with
    [{ Cors.default with allow_headers = ... }]. *)

val middleware : allow_origin:string -> cors:t -> Dream.middleware
(** [middleware ~allow_origin ~cors inner] runs [inner] and adds the CORS response
    headers. A configured allow-list echoes the request's [Origin] only when it matches
    (omitting [Access-Control-Allow-Origin] otherwise) and adds [Vary: Origin]; the
    wildcard form omits credentials. *)

val preflight : Dream.handler
(** An OPTIONS handler that answers [204]. *)
