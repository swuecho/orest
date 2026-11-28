type t = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  cors : Cors.t;
  max_json_body_bytes : int;
  security_headers : Security_headers.t;
  request_timeout_seconds : float option;
  shutdown_timeout_seconds : float;
  log_format : Request_log.format;
  reuse_port : bool;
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
    log_format = Request_log.Text;
    reuse_port = false;
  }
