type t =
  { database_url : string;
    public_todos_url : string;
    interface : string;
    port : int;
    cors_allow_origin : string;
    jwt_secret : string }

let env name ~default =
  Sys.getenv_opt name |> Option.value ~default

let port () =
  let value = env "PORT" ~default:"8080" in
  match int_of_string_opt value with
  | Some port when port > 0 && port <= 65_535 -> port
  | _ -> invalid_arg "PORT must be an integer between 1 and 65535"

let load () =
  { database_url =
      env "DATABASE_URL" ~default:"postgresql://todo:todo@localhost:5439/todobackend";
    public_todos_url =
      env "PUBLIC_TODOS_URL" ~default:"http://localhost:8080/todos";
    interface = env "INTERFACE" ~default:"0.0.0.0";
    port = port ();
    cors_allow_origin = env "CORS_ALLOW_ORIGIN" ~default:"*";
    jwt_secret = env "JWT_SECRET" ~default:"development-only-change-me" }
