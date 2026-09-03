(** Typed inputs delivered to an endpoint handler.

    A handler sees only what the endpoint declared: the authentication context, the
    decoded query and header parameters, and the validated body. It never sees the Dream
    request, so handlers are plain functions that tests can call directly. *)

type ('auth, 'params, 'body) t

val create : auth:'auth -> params:'params -> body:'body -> ('auth, 'params, 'body) t
val auth : ('auth, 'params, 'body) t -> 'auth
val params : ('auth, 'params, 'body) t -> 'params
val body : ('auth, 'params, 'body) t -> 'body
