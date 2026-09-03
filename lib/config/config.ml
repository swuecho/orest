module Port = struct
  type t = int

  let parse = Env_config.Parse.port
  let to_int value = value
end

module Database_url = struct
  type t = string

  let parse value =
    match Uri.scheme (Uri.of_string value) with
    | Some ("postgresql" | "postgres") -> Ok value
    | _ -> Error "must be a PostgreSQL URL"

  let to_string value = value
end

module Public_url = struct
  type t = string

  let parse value =
    let uri = Uri.of_string value in
    match Uri.scheme uri with
    | Some ("http" | "https") when Option.is_some (Uri.host uri) -> Ok value
    | _ -> Error "must be an absolute HTTP or HTTPS URL"

  let to_string value = value
end

module Jwt_secret = struct
  type t = string

  let parse value =
    if String.length value < 16 then Error "must contain at least 16 characters"
    else Ok value

  let to_string value = value
end

type error = Env_config.error = { variable : string; message : string }

type t = {
  database_url : Database_url.t;
  public_todos_url : Public_url.t;
  interface : string;
  port : Port.t;
  cors_allow_origin : string;
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;
  max_json_body_bytes : int;
  shutdown_timeout_seconds : float;
}

let error_message = Env_config.error_message

(* One applicative specification: every variable is parsed and every failure reported
   together, and a field cannot be added without its parser. *)
let specification =
  let open Env_config.Syntax in
  let+ database_url =
    Env_config.variable "DATABASE_URL"
      ~default:"postgresql://todo:todo@localhost:5439/todobackend" Database_url.parse
  and+ public_todos_url =
    Env_config.variable "PUBLIC_TODOS_URL" ~default:"http://localhost:8080/todos"
      Public_url.parse
  and+ interface = Env_config.string "INTERFACE" ~default:"0.0.0.0"
  and+ port = Env_config.variable "PORT" ~default:"8080" Port.parse
  and+ cors_allow_origin = Env_config.string "CORS_ALLOW_ORIGIN" ~default:"*"
  and+ jwt_secret =
    Env_config.variable "JWT_SECRET" ~default:"development-only-change-me"
      Jwt_secret.parse
  and+ jwt_lifetime_seconds =
    Env_config.variable "JWT_LIFETIME_SECONDS" ~default:"604800"
      Env_config.Parse.positive_int
  and+ max_json_body_bytes =
    Env_config.variable "MAX_JSON_BODY_BYTES" ~default:"1048576"
      Env_config.Parse.positive_int
  and+ shutdown_timeout_seconds =
    Env_config.variable "SHUTDOWN_TIMEOUT_SECONDS" ~default:"30"
      Env_config.Parse.positive_float
  in
  {
    database_url;
    public_todos_url;
    interface;
    port;
    cors_allow_origin;
    jwt_secret;
    jwt_lifetime_seconds;
    max_json_body_bytes;
    shutdown_timeout_seconds;
  }

let load_from lookup = Env_config.load specification lookup
let load () = load_from Sys.getenv_opt
