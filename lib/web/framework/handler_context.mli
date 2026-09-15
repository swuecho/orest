(** Typed inputs delivered to an endpoint handler.

    A handler sees only what the endpoint declared: the authentication context, the
    decoded query and header parameters, and the validated body. It never sees the Dream
    request, so handlers are plain functions that tests can call directly.

    [params] is stored as a thunk so the compiler can supply a polymorphic
    {!Request_decoder.no_input} default for endpoints that declare no query or header
    inputs; {!params} forces it. *)

type ('auth, 'params, 'body) t

val create : auth:'auth -> params:'params -> body:'body -> ('auth, 'params, 'body) t
(** [create] stores already-decoded parameters. Use {!create_lazy} to defer forcing an
    existing thunk. *)

val create_lazy :
  auth:'auth -> params:'params Lazy.t -> body:'body -> ('auth, 'params, 'body) t
(** [create_lazy] stores parameters that are forced only when {!params} is called. The
    endpoint compiler uses it so that the implicit no-input default is never observed.
*)

val auth : ('auth, 'params, 'body) t -> 'auth
val params : ('auth, 'params, 'body) t -> 'params
val body : ('auth, 'params, 'body) t -> 'body
