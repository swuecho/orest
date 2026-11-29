type reply = { status : int; body : string; headers : (string * string) list }

let query_of_uri uri =
  Uri.query uri
  |> List.concat_map (fun (name, values) ->
      match values with
      | [] -> [ (name, "") ]
      | values -> List.map (fun value -> (name, value)) values)

let query_of_target target = query_of_uri (Uri.of_string target)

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

let transport (handler : Http.handler) (request : Api_client.request) =
  let open Lwt.Syntax in
  match Http.string_to_method request.method_ with
  | `Other _ -> Lwt.return (Error ("unsupported method " ^ request.method_))
  | meth ->
      let uri = Uri.of_string request.url in
      let target = match Uri.path_and_query uri with "" -> "/" | target -> target in
      let has_host =
        List.exists
          (fun (name, _) -> String.equal (String.lowercase_ascii name) "host")
          request.headers
      in
      let headers =
        if has_host then request.headers
        else ("Host", Uri.host_with_default uri) :: request.headers
      in
      let http_req =
        Http.request ~meth ~target ~headers ~query:(query_of_uri uri)
          ~body:(Http.string_body (Option.value request.body ~default:""))
          ()
      in
      let* response = handler http_req in
      let+ body = Http.read_response_body response in
      Ok
        {
          Api_client.status = Http.status_to_int response.status;
          headers = response.headers;
          body;
        }
