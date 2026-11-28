type reply = { status : int; body : string; headers : (string * string) list }

let query_of_target target =
  let uri = Uri.of_string target in
  Uri.query uri
  |> List.concat_map (fun (name, values) ->
      match values with
      | [] -> [ (name, "") ]
      | values -> List.map (fun value -> (name, value)) values)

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
  Http.request ~meth:method_ ~target ~query:(query_of_target target)
    ~headers:(headers @ authorization @ content_type)
    ~body:(Http.string_body (Option.value json ~default:""))
    ()

let send handler ?token_scheme ?token ?json ?headers ?method_ target =
  let response =
    Http.test handler (request ?token_scheme ?token ?json ?headers ?method_ target)
  in
  {
    status = Http.status_to_int response.status;
    body = Lwt_main.run (Http.read_response_body response);
    headers = response.headers;
  }

let json reply = Yojson.Safe.from_string reply.body
