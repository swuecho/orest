(** Request correlation via the [X-Request-Id] header. *)

val correlate : Http.middleware
(** Honours a short printable inbound [X-Request-Id] or generates one, stores it on the
    request, and returns it on the response. Install it outermost so router misses and
    error responses carry the id too. *)

val current : Http.request -> string option
(** The id assigned by {!correlate}, if the middleware is installed. *)
