(** Environment-backed server settings, split out of the framework core so [Orest_web]
    does not depend on [env_config]. *)

val settings : Orest_web_runtime.Server_settings.t Env_config.t
(** [INTERFACE] (default [0.0.0.0]), [PORT] (8080), [CORS_ALLOW_ORIGIN] ([*]),
    [CORS_ALLOW_METHODS], [CORS_ALLOW_HEADERS], [CORS_EXPOSE_HEADERS],
    [CORS_ALLOW_CREDENTIALS], [CORS_MAX_AGE_SECONDS], [MAX_JSON_BODY_BYTES] (1 MiB),
    [SHUTDOWN_TIMEOUT_SECONDS] (30), [LOG_FORMAT] ([text] or [json], default [text]),
    and [REUSE_PORT] (default [false]). [CORS_ALLOW_ORIGIN] may be [*] or a
    comma-separated allow-list of origins; the list-valued CORS variables are
    comma-separated and default to the framework's headers, methods, and exposed
    headers. *)
