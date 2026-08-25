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

let required_user authenticate next request =
  let* authenticated = Realworld_http.required_user authenticate request in
  match authenticated with
  | Ok user -> next user request
  | Error error -> Realworld_http.respond_error request error

let optional_user authenticate next request =
  let* authenticated = Realworld_http.optional_user authenticate request in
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
      Realworld_http.respond_error request (App_error.Invalid_input errors)

let decode_and_validate_body decoder validate_body request =
  let open Lwt_result.Syntax in
  let* decoded = Http.decode_body decoder request in
  match validate_body decoded with
  | Ok value -> Lwt_result.return value
  | Error errors -> errors |> App_error.invalid_input |> Lwt_result.fail

let validate_result validation =
  validation |> Result.map_error App_error.invalid_input |> Lwt.return

let param_result name parse request =
  Dream.param request name |> parse
  |> Result.map_error (App_error.invalid name)
  |> Lwt.return

let int64_param_result name request =
  match Int64.of_string_opt (Dream.param request name) with
  | Some value -> Lwt_result.return value
  | None -> Lwt_result.fail (App_error.invalid name "is invalid")

let input body next request =
  let* decoded =
    decode_and_validate_body body.Endpoint.decode body.validate request
  in
  match decoded with
  | Ok value -> next value request
  | Error error -> Realworld_http.respond_error request error

let int64_param name next request =
  match Int64.of_string_opt (Dream.param request name) with
  | Some value -> next value request
  | None ->
      Realworld_http.respond_error request (App_error.invalid name "is invalid")

let param name parse next request =
  match parse (Dream.param request name) with
  | Ok value -> next value request
  | Error message ->
      Realworld_http.respond_error request (App_error.invalid name message)
