module Port : sig
  type t

  val to_int : t -> int
end

module Database_url : sig
  type t

  val to_string : t -> string
end

module Public_url : sig
  type t

  val to_string : t -> string
end

module Jwt_secret : sig
  type t

  val to_string : t -> string
end

type error = Env_config.error = { variable : string; message : string }

type t = private {
  database_url : Database_url.t;
  public_todos_url : Public_url.t;
  interface : string;
  port : Port.t;
  cors_allow_origin : string;
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;  (** [JWT_LIFETIME_SECONDS], default seven days. *)
  max_json_body_bytes : int;  (** [MAX_JSON_BODY_BYTES], default 1 MiB. *)
  shutdown_timeout_seconds : float;
      (** [SHUTDOWN_TIMEOUT_SECONDS], default 30. Longest wait for in-flight requests.
      *)
}

val load : unit -> (t, error list) result

val load_from : (string -> string option) -> (t, error list) result
(** [load_from lookup] validates values supplied by [lookup], using defaults for missing
    values. It supports deterministic startup configuration tests. *)

val error_message : error -> string
