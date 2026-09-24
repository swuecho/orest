(** The request-level telemetry span.

    {!Server.handler} installs this around the routing stack. It sets the request's
    {!App_kernel.App_telemetry.t} for the duration of the handler, so database and
    client calls made inside record against the same instance, and it reports one
    [Server] span per request with the method, path, response status, and — when a typed
    endpoint matched — the operation id. *)

val middleware : telemetry:App_telemetry.t -> Dream.middleware
