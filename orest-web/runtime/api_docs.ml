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
    (Dream.html_escape title)

let routes ~title ?(version = "1.0.0") ?(servers = []) endpoints =
  let specification =
    endpoints |> Endpoint.contracts
    |> Openapi_document.json ~title ~version ~servers
    |> Yojson.Safe.to_string
  in
  let html = scalar_html ~title in
  [
    Dream.get "/openapi.json" (fun _request -> Dream.json specification);
    Dream.get "/docs" (fun _request -> Dream.html html);
    (* [Server.strip_head_body] discards the body; these only make Dream match HEAD. *)
    Dream.head "/openapi.json" (fun _request -> Dream.json specification);
    Dream.head "/docs" (fun _request -> Dream.html html);
  ]
