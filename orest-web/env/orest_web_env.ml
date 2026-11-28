let settings =
  let open Env_config.Syntax in
  let+ interface =
    Env_config.string "INTERFACE" ~default:Server_settings.(default.interface)
  and+ port =
    Env_config.variable "PORT"
      ~default:(string_of_int Server_settings.(default.port))
      Env_config.Parse.port
  and+ cors_allow_origin =
    Env_config.string "CORS_ALLOW_ORIGIN"
      ~default:Server_settings.(default.cors_allow_origin)
  and+ allow_methods =
    Env_config.variable "CORS_ALLOW_METHODS"
      ~default:(String.concat "," Cors.default.allow_methods)
      Env_config.Parse.comma_separated
  and+ allow_headers =
    Env_config.variable "CORS_ALLOW_HEADERS"
      ~default:(String.concat "," Cors.default.allow_headers)
      Env_config.Parse.comma_separated
  and+ expose_headers =
    Env_config.variable "CORS_EXPOSE_HEADERS"
      ~default:(String.concat "," Cors.default.expose_headers)
      Env_config.Parse.comma_separated
  and+ allow_credentials =
    Env_config.variable "CORS_ALLOW_CREDENTIALS"
      ~default:(string_of_bool Cors.default.allow_credentials)
      Env_config.Parse.bool
  and+ max_age_seconds =
    Env_config.variable "CORS_MAX_AGE_SECONDS"
      ~default:(string_of_int Cors.default.max_age_seconds)
      Env_config.Parse.positive_int
  and+ max_json_body_bytes =
    Env_config.variable "MAX_JSON_BODY_BYTES"
      ~default:(string_of_int Request_body.default_max_json_body_bytes)
      Env_config.Parse.positive_int
  and+ request_timeout_seconds =
    Env_config.variable "REQUEST_TIMEOUT_SECONDS" ~default:"" (fun value ->
        match String.trim value with
        | "" -> Ok None
        | value -> (
            match float_of_string_opt value with
            | Some seconds when seconds > 0. -> Ok (Some seconds)
            | _ ->
                Error "must be a positive number of seconds, or empty for no deadline"))
  and+ security_headers =
    Env_config.variable "SECURITY_HEADERS" ~default:"true" Env_config.Parse.bool
  and+ shutdown_timeout_seconds =
    Env_config.variable "SHUTDOWN_TIMEOUT_SECONDS"
      ~default:(string_of_float Server_settings.(default.shutdown_timeout_seconds))
      Env_config.Parse.positive_float
  and+ log_format =
    Env_config.variable "LOG_FORMAT" ~default:"text" (fun value ->
        match String.lowercase_ascii (String.trim value) with
        | "text" -> Ok Request_log.Text
        | "json" -> Ok Request_log.Json
        | _ -> Error "must be \"text\" or \"json\"")
  and+ reuse_port =
    Env_config.variable "REUSE_PORT"
      ~default:(string_of_bool Server_settings.(default.reuse_port))
      Env_config.Parse.bool
  in
  {
    Server_settings.interface;
    port;
    cors_allow_origin;
    cors =
      {
        allow_methods;
        allow_headers;
        expose_headers;
        allow_credentials;
        max_age_seconds;
      };
    max_json_body_bytes;
    security_headers =
      (if security_headers then Security_headers.default else Security_headers.none);
    request_timeout_seconds;
    shutdown_timeout_seconds;
    log_format;
    reuse_port;
  }
