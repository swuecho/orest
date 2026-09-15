(* One deadline per request. The handler runs inside [App_effect.run_with_deadline], so
   database calls and outbound HTTP calls created while it is in scope read the remaining
   budget. [Lwt.pick] cancels the handler when the budget is spent, and that cancellation
   unwinds through finalizers, which is what lets a connection be released. The timeout
   response is rendered by the server's error responder and then flows back through the
   CORS, HEAD, logging, and correlation middleware that wrap this one. *)

let timeout_error seconds =
  App_error.infrastructure_failure ~component:"server" ~operation:"request"
    ~kind:App_error.Timeout
    ~diagnostic:(Printf.sprintf "request deadline of %.3fs exceeded" seconds)

let middleware ~respond ~request_timeout_seconds inner request =
  match request_timeout_seconds with
  | None -> inner request
  | Some seconds ->
      let deadline = Unix.gettimeofday () +. seconds in
      App_effect.run_with_deadline deadline (fun () ->
          let open Lwt.Syntax in
          Lwt.pick
            [
              inner request;
              (let* () = Lwt_unix.sleep seconds in
               respond request (timeout_error seconds));
            ])
