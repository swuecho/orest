open Lwt.Syntax

let cors ~allow_origin inner request =
  let* response = inner request in
  [
    ("Access-Control-Allow-Origin", allow_origin);
    ("Access-Control-Allow-Headers", "Accept, Authorization, Content-Type");
    ("Access-Control-Allow-Methods", "GET, HEAD, POST, DELETE, OPTIONS, PUT, PATCH");
  ]
  |> List.iter (fun (name, value) -> Dream.add_header response name value);
  Lwt.return response
