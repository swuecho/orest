(** Plain server settings: a programmatic record, with no environment dependency.

    {!Orest_web_env.settings} builds a [t Env_config.t] from the documented environment
    variables for applications that want environment configuration. *)

type t = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  cors : Cors.t;
  max_json_body_bytes : int;
  shutdown_timeout_seconds : float;  (** Longest wait for in-flight requests. *)
}

val default : t
(** [0.0.0.0:8080], wildcard origin, one mebibyte body limit, and a 30-second drain. *)

val make :
  ?interface:string ->
  ?port:int ->
  ?cors_allow_origin:string ->
  ?cors:Cors.t ->
  ?max_json_body_bytes:int ->
  ?shutdown_timeout_seconds:float ->
  unit ->
  t
(** [make ()] builds settings, defaulting each field to {!default}. *)
