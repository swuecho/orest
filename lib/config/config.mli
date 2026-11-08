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
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;  (** [JWT_LIFETIME_SECONDS], default seven days. *)
  database_statement_timeout_ms : int option;
      (** [DATABASE_STATEMENT_TIMEOUT_MS], default [0] (no timeout). A positive value is
          applied as PostgreSQL [statement_timeout] on every new pooled connection. *)
  otel_exporter_otlp_endpoint : string option;
      (** [OTEL_EXPORTER_OTLP_ENDPOINT], unset by default. When set, telemetry spans are
          exported as OTLP/HTTP to this collector base URL; spans are sent to
          [<endpoint>/v1/traces]. *)
  otel_service_name : string;
      (** [OTEL_SERVICE_NAME], default ["orest"]. The OTLP resource attribute
          [service.name]. *)
  trusted_proxies : Unix.inet_addr list;
      (** [TRUSTED_PROXIES], default empty. Comma-separated addresses of the reverse
          proxies in front of the API. A request arriving from one of them is attributed
          to the client named in [X-Forwarded-For] for rate limiting; see
          {!Orest_web_runtime.Rate_limit.client_address}. *)
  server : Orest_web_runtime.Server_settings.t;
      (** Listening, CORS, body limit, and shutdown settings; see
          {!Orest_web_runtime.Server_settings.t}. *)
}

val load : unit -> (t, error list) result

val load_from : (string -> string option) -> (t, error list) result
(** [load_from lookup] validates values supplied by [lookup], using defaults for missing
    values. It supports deterministic startup configuration tests. *)

val error_message : error -> string
