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
  public_api_url : Public_url.t;
  public_todos_url : Public_url.t;
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;
  server : Orest_web.Server.settings;
}

let error_message = Env_config.error_message

(* One applicative specification: every variable is parsed and every failure reported
   together, and a field cannot be added without its parser. *)
let specification =
  let open Env_config.Syntax in
  let+ database_url =
    Env_config.variable "DATABASE_URL"
      ~default:"postgresql://todo:todo@localhost:5439/todobackend" Database_url.parse
  and+ public_api_url =
    Env_config.variable "PUBLIC_API_URL" ~default:"http://localhost:8080"
      Public_url.parse
  and+ public_todos_url =
    Env_config.variable "PUBLIC_TODOS_URL" ~default:"http://localhost:8080/todos"
      Public_url.parse
  and+ jwt_secret =
    Env_config.variable "JWT_SECRET" ~default:"development-only-change-me"
      Jwt_secret.parse
  and+ jwt_lifetime_seconds =
    Env_config.variable "JWT_LIFETIME_SECONDS" ~default:"604800"
      Env_config.Parse.positive_int
  and+ server = Orest_web.Server.settings in
  {
    database_url;
    public_api_url;
    public_todos_url;
    jwt_secret;
    jwt_lifetime_seconds;
    server;
  }

let load_from lookup = Env_config.load specification lookup
let load () = load_from Sys.getenv_opt
