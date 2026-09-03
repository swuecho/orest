let scalar_html =
  {|<!doctype html>
<html>
  <head>
    <title>Todo Backend API Reference</title>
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

let routes endpoints =
  let specification =
    endpoints |> Endpoint.contracts |> Openapi_document.json |> Yojson.Safe.to_string
  in
  [
    Dream.get "/openapi.json" (fun _request -> Dream.json specification);
    Dream.get "/docs" (fun _request -> Dream.html scalar_html);
  ]
