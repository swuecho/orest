(** Request logging with correlation ids.

    {!Server.handler} installs this instead of Dream's default logger, so each request
    logs one line with its method, target, status, duration, request id, and trace id.
    The ids come from {!Request_id} and {!Request_trace}, which are established by the
    middleware that wraps this one. *)

val middleware : Dream.middleware
