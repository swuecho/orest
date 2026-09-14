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
  public_api_url : Public_url.t;
      (** [PUBLIC_API_URL], the API root advertised in the OpenAPI [servers] array;
          default [http://localhost:8080]. *)
  public_todos_url : Public_url.t;
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;  (** [JWT_LIFETIME_SECONDS], default seven days. *)
  server : Orest_web.Server.settings;
      (** Listening, CORS, body limit, and shutdown settings; see
          {!Orest_web.Server.settings}. *)
}

val load : unit -> (t, error list) result

val load_from : (string -> string option) -> (t, error list) result
(** [load_from lookup] validates values supplied by [lookup], using defaults for missing
    values. It supports deterministic startup configuration tests. *)

val error_message : error -> string
