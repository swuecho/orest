let html_escape text =
  let buffer = Buffer.create (String.length text) in
  String.iter
    (function
      | '&' -> Buffer.add_string buffer "&amp;"
      | '<' -> Buffer.add_string buffer "&lt;"
      | '>' -> Buffer.add_string buffer "&gt;"
      | '"' -> Buffer.add_string buffer "&quot;"
      | '\'' -> Buffer.add_string buffer "&#39;"
      | c -> Buffer.add_char buffer c)
    text;
  Buffer.contents buffer

let scalar_html ~title =
  Printf.sprintf
    {|<!doctype html>
<html>
  <head>
    <title>%s</title>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
  </head>
  <body>
    <div id="app"></div>
    <script src="https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.66.1"></script>
    <script>
      Scalar.createApiReference('#app', {
        url: '/openapi.json',
        theme: 'default'
      })
    </script>
  </body>
</html>|}
    (html_escape title)

let routes ~title ?(version = "1.0.0") ?(servers = []) endpoints =
  let specification =
    endpoints |> Endpoint.contracts
    |> Openapi_document.json ~title ~version ~servers
    |> Yojson.Safe.to_string
  in
  let html = scalar_html ~title in
  [
    Router.get "/openapi.json" (fun _request ->
        Lwt.return (Http.json ~status:`OK specification));
    Router.get "/docs" (fun _request -> Lwt.return (Http.html ~status:`OK html));
    (* [Server.strip_head_body] discards the body; these only make the router match HEAD. *)
    Router.head "/openapi.json" (fun _request ->
        Lwt.return (Http.json ~status:`OK specification));
    Router.head "/docs" (fun _request -> Lwt.return (Http.html ~status:`OK html));
  ]
