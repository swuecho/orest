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

val client_address : Dream.request -> string
(** The client's address with the ephemeral port removed, for use as a default key. It
    does not consult [X-Forwarded-For]; a deployment behind a proxy passes its own
    [~key] if it wants to trust the forwarded address. *)

val middleware :
  ?respond:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  ?key:(Dream.request -> string option) ->
  t ->
  Dream.middleware
(** [middleware t] limits requests by the default key, the client address. Pass [~key]
    to limit a subset (returning [None] for everything else) or to key by something
    other than the address, and [~respond] to render the [429] with a custom error body.
*)
