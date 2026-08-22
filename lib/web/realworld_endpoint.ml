open Lwt.Syntax

module Operation = struct
  type 'a t = ('a, App_error.t) result Lwt.t

  let return value = Lwt.return (Ok value)
  let of_result result = Lwt.return result

  let bind operation next =
    Lwt.bind operation (function
      | Ok value -> next value
      | Error error -> Lwt.return (Error error))

  let of_validation validation =
    validation
    |> Result.map_error (fun errors -> App_error.Invalid_input errors)
    |> of_result

  module Syntax = struct
    let ( let* ) = bind
  end
end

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

let int64_param name next request =
  match Int64.of_string_opt (Dream.param request name) with
  | Some value -> next value request
  | None ->
      Realworld_http.respond_error request
        (App_error.invalid name "is invalid")

let param name parse next request =
  match parse (Dream.param request name) with
  | Ok value -> next value request
  | Error message ->
      Realworld_http.respond_error request (App_error.invalid name message)
