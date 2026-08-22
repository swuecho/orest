open Lwt.Syntax

let respond request ?(status = `OK) encode operation =
  let* result = operation in
  match result with
  | Ok value -> Http.json ~status (encode value)
  | Error error -> Realworld_http.respond_error request error

let no_content request operation =
  let* result = operation in
  match result with
  | Ok () -> Dream.empty `No_Content
  | Error error -> Realworld_http.respond_error request error

let required_user service next request =
  let* authenticated = Realworld_http.required_user service request in
  match authenticated with
  | Ok user -> next user request
  | Error error -> Realworld_http.respond_error request error

let optional_user service next request =
  let* authenticated = Realworld_http.optional_user service request in
  match authenticated with
  | Ok user -> next user request
  | Error error -> Realworld_http.respond_error request error

let decode decoder next request =
  let* decoded = Http.decode_body decoder request in
  match decoded with
  | Ok body -> next body request
  | Error error -> Realworld_http.respond_error request error

let validate validation next request =
  match validation with
  | Ok command -> next command request
  | Error errors ->
      Realworld_http.respond_error request (App_error.Validation_errors errors)

let int64_param name next request =
  match Int64.of_string_opt (Dream.param request name) with
  | Some value -> next value request
  | None ->
      Realworld_http.respond_error request
        (App_error.Validation_errors
           [ { Validation.field = name; message = "is invalid" } ])
