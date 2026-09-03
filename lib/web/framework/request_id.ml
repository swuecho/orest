open Lwt.Syntax

let request_id_header = "X-Request-Id"

let request_id_field : string Dream.field =
  Dream.new_field ~name:"request_id" ~show_value:Fun.id ()

let current request = Dream.field request request_id_field
let random_state = lazy (Random.State.make_self_init ())

let generate_request_id () =
  let state = Lazy.force random_state in
  String.init 16 (fun _ -> "0123456789abcdef".[Random.State.int state 16])

(* Inbound ids are honoured only when they are short printable tokens, so a client cannot
   inject whitespace or control characters into log lines. *)
let acceptable_request_id value =
  let length = String.length value in
  length > 0 && length <= 128
  && String.for_all (fun c -> Char.code c > 0x20 && Char.code c < 0x7f) value

(* Correlates one request across the infrastructure-failure log and the client's
   response. Installed outermost, so router 404s and error responses carry the id too. *)
let correlate inner request =
  let id =
    match Dream.header request request_id_header with
    | Some value when acceptable_request_id value -> value
    | _ -> generate_request_id ()
  in
  Dream.set_field request request_id_field id;
  let* response = inner request in
  Dream.set_header response request_id_header id;
  Lwt.return response
