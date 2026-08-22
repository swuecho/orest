open Lwt.Syntax

let id_param request =
  match Int64.of_string_opt (Dream.param request "id") with
  | Some id -> Ok id
  | None -> Error (App_error.Invalid_request "invalid todo id")

let routes ~(service : Todo_service.t) ~public_todos_url =
  let response_json = Todo_dto.response_json ~public_todos_url in

  let get_all request =
    let* result = service.list () in
    match result with
    | Ok todos -> Http.json (`List (List.map response_json todos))
    | Error error -> Http.respond_error request error
  in

  let get_one request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* result = service.get id in
        (match result with
        | Ok todo -> Http.json (response_json todo)
        | Error error -> Http.respond_error request error)
  in

  let create request =
    let* decoded = Http.decode_body Todo_dto.create_request_of_yojson request in
    match decoded with
    | Error error -> Http.respond_error request error
    | Ok body ->
        let* result = service.create (Todo_dto.create_command body) in
        (match result with
        | Ok todo -> Http.json ~status:`Created (response_json todo)
        | Error error -> Http.respond_error request error)
  in

  let patch request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* decoded = Http.decode_body Todo_dto.patch_request_of_yojson request in
        (match decoded with
        | Error error -> Http.respond_error request error
        | Ok body ->
            let* result = service.patch id (Todo_dto.patch_command body) in
            (match result with
            | Ok todo -> Http.json (response_json todo)
            | Error error -> Http.respond_error request error))
  in

  let delete_one request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* result = service.delete id in
        (match result with
        | Ok () -> Dream.empty `No_Content
        | Error error -> Http.respond_error request error)
  in

  let delete_all request =
    let* result = service.delete_all () in
    match result with
    | Ok () -> Dream.empty `No_Content
    | Error error -> Http.respond_error request error
  in

  [ Dream.get "/todos" get_all;
    Dream.post "/todos" create;
    Dream.delete "/todos" delete_all;
    Dream.get "/todos/:id" get_one;
    Dream.patch "/todos/:id" patch;
    Dream.delete "/todos/:id" delete_one ]
