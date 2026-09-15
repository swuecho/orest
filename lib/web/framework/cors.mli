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

val default_allow_methods : string list
val default_allow_headers : string list
val default_expose_headers : string list
val default_allow_credentials : bool
val default_max_age_seconds : int
val default : t

val make :
  ?allow_methods:string list ->
  ?allow_headers:string list ->
  ?expose_headers:string list ->
  ?allow_credentials:bool ->
  ?max_age_seconds:int ->
  unit ->
  t
(** [make ()] builds a policy, defaulting each field to the value above. *)

val middleware : allow_origin:string -> cors:t -> Dream.middleware
(** [middleware ~allow_origin ~cors inner] runs [inner] and adds the CORS response
    headers. A configured allow-list echoes the request's [Origin] when it is allowed
    and adds [Vary: Origin]; the wildcard form omits credentials. *)

val preflight : Dream.handler
(** An OPTIONS handler that answers [204]. *)
