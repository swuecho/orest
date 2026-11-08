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

module Database_statement_timeout = struct
  (* [0] disables the timeout; a positive value is a number of milliseconds. *)
  let parse value =
    match int_of_string_opt (String.trim value) with
    | Some 0 -> Ok None
    | Some milliseconds when milliseconds > 0 -> Ok (Some milliseconds)
    | _ -> Error "must be a non-negative integer number of milliseconds"
end

module Otel_endpoint = struct
  (* An unset or empty value disables export. *)
  let parse value =
    match String.trim value with
    | "" -> Ok None
    | value -> (
        let uri = Uri.of_string value in
        match Uri.scheme uri with
        | Some ("http" | "https") when Option.is_some (Uri.host uri) -> Ok (Some value)
        | _ -> Error "must be an absolute HTTP or HTTPS URL, or empty to disable")
end

module Trusted_proxies = struct
  (* Exact IPv4 or IPv6 addresses, comma-separated; empty trusts no proxy. *)
  let address text =
    match Unix.inet_addr_of_string text with
    | address -> Some address
    | exception Failure _ -> None

  let parse value =
    Result.bind (Env_config.Parse.comma_separated value) (fun entries ->
        match List.find_opt (fun text -> Option.is_none (address text)) entries with
        | Some text ->
            Error
              (Printf.sprintf "must be a comma-separated list of IP addresses (got %S)"
                 text)
        | None -> Ok (List.filter_map address entries))
end

type error = Env_config.error = { variable : string; message : string }

type t = {
  database_url : Database_url.t;
  public_api_url : Public_url.t;
  jwt_secret : Jwt_secret.t;
  jwt_lifetime_seconds : int;
  database_statement_timeout_ms : int option;
  otel_exporter_otlp_endpoint : string option;
  otel_service_name : string;
  trusted_proxies : Unix.inet_addr list;
  server : Orest_web_runtime.Server_settings.t;
}

let error_message = Env_config.error_message

(* One applicative specification: every variable is parsed and every failure reported
   together, and a field cannot be added without its parser. *)
let specification =
  let open Env_config.Syntax in
  let+ database_url =
    Env_config.variable "DATABASE_URL"
      ~default:"postgresql://orest:orest@localhost:5439/orest" Database_url.parse
  and+ public_api_url =
    Env_config.variable "PUBLIC_API_URL" ~default:"http://localhost:8080"
      Public_url.parse
  and+ jwt_secret =
    Env_config.variable "JWT_SECRET" ~default:"development-only-change-me"
      Jwt_secret.parse
  and+ jwt_lifetime_seconds =
    Env_config.variable "JWT_LIFETIME_SECONDS" ~default:"604800"
      Env_config.Parse.positive_int
  and+ database_statement_timeout_ms =
    Env_config.variable "DATABASE_STATEMENT_TIMEOUT_MS" ~default:"0"
      Database_statement_timeout.parse
  and+ otel_exporter_otlp_endpoint =
    Env_config.variable "OTEL_EXPORTER_OTLP_ENDPOINT" ~default:"" Otel_endpoint.parse
  and+ otel_service_name =
    Env_config.variable "OTEL_SERVICE_NAME" ~default:"orest" (fun value ->
        match String.trim value with
        | "" -> Error "must not be empty"
        | value -> Ok value)
  and+ trusted_proxies =
    Env_config.variable "TRUSTED_PROXIES" ~default:"" Trusted_proxies.parse
  and+ server = Orest_web_env.settings in
  {
    database_url;
    public_api_url;
    jwt_secret;
    jwt_lifetime_seconds;
    database_statement_timeout_ms;
    otel_exporter_otlp_endpoint;
    otel_service_name;
    trusted_proxies;
    server;
  }

let load_from lookup = Env_config.load specification lookup
let load () = load_from Sys.getenv_opt
