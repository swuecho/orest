(** Plain server settings: a programmatic record, with no environment dependency.

    {!Orest_web_env.settings} builds a [t Env_config.t] from the documented environment
    variables for applications that want environment configuration. *)

type t = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  cors : Cors.t;
  max_json_body_bytes : int;
  security_headers : Security_headers.t;
      (** Response security headers; see {!Security_headers}. *)
  request_timeout_seconds : float option;
      (** Per-request deadline in seconds, or [None] for no deadline. A request that
          outlives it is cancelled and answered as a [Timeout] infrastructure failure.
      *)
  shutdown_timeout_seconds : float;  (** Longest wait for in-flight requests. *)
  log_format : Request_log.format;
      (** Access log output format: {!Request_log.Text} (default) or
          {!Request_log.Json}. *)
  reuse_port : bool;
      (** Whether to set [Unix.SO_REUSEPORT] on the listening socket for multi-process
          scaling on Linux (default [false]). *)
}

val default : t
(** [0.0.0.0:8080], wildcard origin, one mebibyte body limit, the default security
    headers, no request deadline, and a 30-second drain. Change a field with
    [{ Server_settings.default with port = 9000 }]. *)
