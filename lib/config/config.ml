module Port = struct
  type t = int

  let parse value =
    match int_of_string_opt value with
    | Some port when port > 0 && port <= 65_535 -> Ok port
    | _ -> Error "must be an integer between 1 and 65535"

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

let positive_int value =
  match int_of_string_opt value with
  | Some count when count > 0 -> Ok count
  | _ -> Error "must be a positive integer"

let positive_seconds value =
  match float_of_string_opt value with
  | Some seconds when seconds > 0. -> Ok seconds
  | _ -> Error "must be a positive number of seconds"

type error = { variable : string; message : string }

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

let error_message error = Printf.sprintf "%s %s" error.variable error.message

let parse variable parser value =
  parser value |> Result.map_error (fun message -> { variable; message })

let load_from lookup =
  let env name ~default = lookup name |> Option.value ~default in
  let database_url =
    env "DATABASE_URL" ~default:"postgresql://todo:todo@localhost:5439/todobackend"
    |> parse "DATABASE_URL" Database_url.parse
  in
  let public_todos_url =
    env "PUBLIC_TODOS_URL" ~default:"http://localhost:8080/todos"
    |> parse "PUBLIC_TODOS_URL" Public_url.parse
  in
  let port = env "PORT" ~default:"8080" |> parse "PORT" Port.parse in
  let jwt_secret =
    env "JWT_SECRET" ~default:"development-only-change-me"
    |> parse "JWT_SECRET" Jwt_secret.parse
  in
  let jwt_lifetime_seconds =
    env "JWT_LIFETIME_SECONDS" ~default:"604800"
    |> parse "JWT_LIFETIME_SECONDS" positive_int
  in
  let max_json_body_bytes =
    env "MAX_JSON_BODY_BYTES" ~default:"1048576"
    |> parse "MAX_JSON_BODY_BYTES" positive_int
  in
  let shutdown_timeout_seconds =
    env "SHUTDOWN_TIMEOUT_SECONDS" ~default:"30"
    |> parse "SHUTDOWN_TIMEOUT_SECONDS" positive_seconds
  in
  let failure result = Result.fold ~ok:(fun _ -> None) ~error:Option.some result in
  let errors =
    List.filter_map Fun.id
      [
        failure database_url;
        failure public_todos_url;
        failure port;
        failure jwt_secret;
        failure jwt_lifetime_seconds;
        failure max_json_body_bytes;
        failure shutdown_timeout_seconds;
      ]
  in
  match errors with
  | [] ->
      (* Every result is [Ok] when no failure was collected. *)
      Ok
        {
          database_url = Result.get_ok database_url;
          public_todos_url = Result.get_ok public_todos_url;
          interface = env "INTERFACE" ~default:"0.0.0.0";
          port = Result.get_ok port;
          cors_allow_origin = env "CORS_ALLOW_ORIGIN" ~default:"*";
          jwt_secret = Result.get_ok jwt_secret;
          jwt_lifetime_seconds = Result.get_ok jwt_lifetime_seconds;
          max_json_body_bytes = Result.get_ok max_json_body_bytes;
          shutdown_timeout_seconds = Result.get_ok shutdown_timeout_seconds;
        }
  | errors -> Error errors

let load () = load_from Sys.getenv_opt
