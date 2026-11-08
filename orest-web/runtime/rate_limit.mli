(** An in-memory, fixed-window rate limiter.

    It is meant to protect a process from expensive or abusive traffic, such as repeated
    password hashing on login. {!middleware} admits requests while the key's window has
    room and otherwise answers [429] with a [Retry-After] header, rendered through the
    error responder. A key function returns [None] for requests that must not be
    limited, so an application chooses which routes to protect. *)

type t

val create : limit:int -> window_seconds:float -> unit -> t
(** [create ~limit ~window_seconds ()] allows [limit] requests per key per window.
    Raises [Invalid_argument] for a non-positive limit or window. *)

val check : ?now:float -> t -> string -> (unit, int) result
(** [check t key] records one request for [key]. [Ok ()] when it is admitted, or
    [Error retry_after_seconds] when the window is full. [now] is injectable for tests.
*)

val client_address : ?trusted_proxies:Unix.inet_addr list -> Dream.request -> string
(** The client's address, without the ephemeral port or IPv6 brackets, for use as a key.

    By default it is the connection's peer address and [X-Forwarded-For] is ignored, so
    a client cannot choose its own key. Behind a reverse proxy every connection comes
    from the proxy, which would put all clients under one key; list the proxy's address
    in [trusted_proxies]. When the peer is trusted, [X-Forwarded-For] is read from the
    right, skipping trusted addresses, and the first other entry is the client. Entries
    to the left of it, which the client could have written, are ignored. *)

val middleware :
  ?policy:Error_policy.t ->
  ?key:(Dream.request -> string option) ->
  t ->
  Dream.middleware
(** [middleware t] limits requests by the default key, the client address. Pass [~key]
    to limit a subset (returning [None] for everything else) or to key by something
    other than the address, and the API's [~policy] so the [429] carries its error body.
*)
