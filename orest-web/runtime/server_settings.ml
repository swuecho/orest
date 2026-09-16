type t = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  cors : Cors.t;
  max_json_body_bytes : int;
  security_headers : Security_headers.t;
  request_timeout_seconds : float option;
  shutdown_timeout_seconds : float;
}

let default =
  {
    interface = "0.0.0.0";
    port = 8080;
    cors_allow_origin = "*";
    cors = Cors.default;
    max_json_body_bytes = Request_body.default_max_json_body_bytes;
    security_headers = Security_headers.default;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 30.;
  }

let make ?(interface = default.interface) ?(port = default.port)
    ?(cors_allow_origin = default.cors_allow_origin) ?(cors = default.cors)
    ?(max_json_body_bytes = default.max_json_body_bytes)
    ?(security_headers = default.security_headers)
    ?(request_timeout_seconds = default.request_timeout_seconds)
    ?(shutdown_timeout_seconds = default.shutdown_timeout_seconds) () =
  {
    interface;
    port;
    cors_allow_origin;
    cors;
    max_json_body_bytes;
    security_headers;
    request_timeout_seconds;
    shutdown_timeout_seconds;
  }
