type reply = { status : int; body : string; headers : (string * string) list }

let request ?(token_scheme = "Bearer") ?token ?json ?(headers = []) ?(method_ = `GET)
    target =
  let authorization =
    match token with
    | Some token -> [ ("Authorization", token_scheme ^ " " ^ token) ]
    | None -> []
  in
  let content_type =
    match json with Some _ -> [ ("Content-Type", "application/json") ] | None -> []
  in
  Dream.request ~method_ ~target
    ~headers:(headers @ authorization @ content_type)
    (Option.value json ~default:"")

let send handler ?token_scheme ?token ?json ?headers ?method_ target =
  let response =
    Dream.test handler (request ?token_scheme ?token ?json ?headers ?method_ target)
  in
  {
    status = Dream.status response |> Dream.status_to_int;
    body = Lwt_main.run (Dream.body response);
    headers = Dream.all_headers response;
  }

let json reply = Yojson.Safe.from_string reply.body
