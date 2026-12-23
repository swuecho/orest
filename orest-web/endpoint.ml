(* An implemented endpoint: a spec, its handler, and the authentication policy that
   resolves the spec's documented security, compiled into a transport-neutral handler.

   A handler receives its inputs as curried arguments: the route's path parameters and
   query inputs in route order, then the authentication context, then the validated
   body ([()] for an operation without one). *)

type t = {
  contract : Api_contract.operation;
  handle : Http.request -> Http.response Lwt.t;
}

(* The codec's presence decides whether the body is read at all and what an absent body
   means, so one path serves required, optional, and ignored bodies. *)
let read_body body max_bytes request =
  let open Lwt.Syntax in
  let decode_payload payload =
    match Api_codec.Request.decode_and_validate body payload with
    | Ok value -> Ok (Ok value)
    | Error (`Invalid errors) -> Ok (Error (`App (App_error.Invalid_input errors)))
    | Error (`Malformed malformed) ->
        Ok (Error (`Request (Request_error.Malformed_body malformed)))
  in
  let json value = decode_payload (Api_codec.Request.Json value) in
  let form value = decode_payload (Api_codec.Request.Form value) in
  (* The codec's media picks the reader, so a JSON endpoint and a form endpoint share
     the limits and the error mapping. *)
  let read_required, read_optional =
    match Api_codec.Request.media body with
    | `Json ->
        ( Request_body.decode_body ?max_bytes json,
          Request_body.decode_optional_body ?max_bytes json )
    | `Form ->
        ( Request_body.decode_form ?max_bytes form,
          Request_body.decode_optional_form ?max_bytes form )
  in
  match Api_codec.Request.presence body with
  | Api_codec.Request.Ignored value -> Lwt.return (Ok value)
  | Api_codec.Request.Required -> (
      let+ decoded = read_required request in
      match decoded with Error error -> Error (`Request error) | Ok result -> result)
  | Api_codec.Request.Optional absent -> (
      let+ decoded = read_optional request in
      match decoded with
      | Error error -> Error (`Request error)
      | Ok None -> Ok absent
      | Ok (Some result) -> result)

(* An operation that accepts an [Idempotency-Key] runs a request with a new key, replays
   the stored response of a repeated one, and refuses a key reused for other content or
   still running. Runs after authentication so unauthenticated requests neither buffer
   bodies nor occupy the store. [abandon] runs under a fresh cleanup deadline so a timed-out
   request still releases its key in a remote store. *)
let idempotent ~operation_id ~policy ~max_body_bytes run request =
  let open Lwt.Syntax in
  let invalid message =
    Lwt.return
      (Error_policy.respond_error policy request
         (App_error.Invalid_input [ { field = Idempotency.header; message } ]))
  in
  let abandon_with_budget (store : Idempotency.store) ~key =
    App_effect.run_with_deadline
      (Unix.gettimeofday () +. 5.0)
      (fun () -> store.abandon ~key)
  in
  match (Http.header request Idempotency.header, Http.idempotency request) with
  | None, _ | _, None -> run request
  | Some key, Some _ when key = "" || String.length key > Idempotency.max_key_length ->
      invalid (Printf.sprintf "must be 1 to %d characters" Idempotency.max_key_length)
  | Some key, Some (store : Idempotency.store) -> (
      let max_bytes = Request_body.body_limit_for ?max_bytes:max_body_bytes request in
      let* body = Request_body.read_body ~max_bytes request in
      match body with
      | Error error ->
          Lwt.return (Error_policy.respond_request_error policy request error)
      | Ok body -> (
          let request = Http.with_body request (Http.string_body body) in
          let credentials =
            String.concat "\000"
              [
                Option.value (Http.header request "Authorization") ~default:"";
                String.concat "; " (Http.headers request "Cookie");
              ]
          in
          let key =
            String.concat ":"
              [ operation_id; Digest.to_hex (Digest.string credentials); key ]
          in
          let fingerprint =
            Digest.to_hex
              (Digest.string (String.concat "\000" [ Http.target request; body ]))
          in
          let* outcome = store.start ~key ~fingerprint in
          match outcome with
          | Idempotency.Mismatch -> invalid "was already used for a different request"
          | Idempotency.In_progress ->
              Lwt.return
                (Error_policy.respond_error policy request
                   (App_error.Conflict Idempotency.header))
          | Idempotency.Replay (stored : Idempotency.response) ->
              Lwt.return
                {
                  Http.status = Http.int_to_status stored.status;
                  headers = stored.headers @ [ ("Idempotent-Replayed", "true") ];
                  body = stored.body;
                  stream = None;
                }
          | Idempotency.Started ->
              (* A server error, or a stream that cannot be stored, leaves the key free
                 so a retry runs again. *)
              Lwt.try_bind
                (fun () -> run request)
                (fun (response : Http.response) ->
                  let status = Http.status_to_int response.status in
                  let+ () =
                    if status >= 500 || Option.is_some response.stream then
                      abandon_with_budget store ~key
                    else
                      store.finish ~key
                        { status; headers = response.headers; body = response.body }
                  in
                  response)
                (fun exn ->
                  let* () = abandon_with_budget store ~key in
                  Lwt.fail exn)))

let implement (type fn context h bw b out ow c)
    (spec : (fn, context -> h, bw, b, out, ow, out App_effect.t, h, c) Spec.t)
    ~(auth : context Authentication.policy) (handler : fn) =
  let open Lwt.Syntax in
  let contract = Spec.contract spec in
  let operation_id = contract.operation_id in
  (* The spec documents the security; the policy enforces it. A policy that enforces
     something else would make the contract lie, so the pair is checked once, where the
     endpoint is built. *)
  if Authentication.security auth <> contract.security then
    invalid_arg
      (Printf.sprintf
         "endpoint %s: the authentication policy does not match the spec's security"
         operation_id);
  let policy = Spec.policy spec in
  let route = Spec.route spec in
  let body = Spec.body spec in
  let response = Spec.response spec in
  let max_body_bytes = Spec.max_body_bytes spec in
  let respond_error request error =
    Lwt.return (Error_policy.respond_error policy request error)
  in
  (* Authentication runs first, then idempotency (when enabled), then path and query
     decoding, then the body; the first failure is answered and the handler never runs.
     Every invalid path and query input is reported together. *)
  let run_authenticated context request =
    match Route.apply route request handler with
    | Error error -> respond_error request error
    | Ok applied -> (
        match Spec.arity spec with
        | Spec.No_body -> (
            let+ result = applied context in
            match result with
            | Ok output -> Response.Internal.render response output
            | Error error -> Error_policy.respond_error policy request error)
        | Spec.Body -> (
            let* input = read_body body max_body_bytes request in
            match input with
            | Error (`Request error) ->
                Lwt.return (Error_policy.respond_request_error policy request error)
            | Error (`App error) -> respond_error request error
            | Ok input -> (
                let+ result = applied context input in
                match result with
                | Ok output -> Response.Internal.render response output
                | Error error -> Error_policy.respond_error policy request error)))
  in
  let handle request =
    let* context = Authentication.resolve auth request in
    match context with
    | Error error -> respond_error request error
    | Ok context ->
        let run = run_authenticated context in
        if Spec.idempotent spec then
          idempotent ~operation_id ~policy ~max_body_bytes run request
        else run request
  in
  (* Exceptions escaping a handler never reach a server's default error page. They are
     rendered by the endpoint's own error responder as an unexpected infrastructure
     failure labelled with the operation id. Lwt cancellation is propagated unchanged. *)
  {
    contract;
    handle =
      Error_policy.guard policy ~component:"handler" ~operation:operation_id handle;
  }

(* [implement], with its policy and handler still waiting for what they close over. The
   spec is already there, which is the point: a list of these is a contract before it
   is a server. *)
type ('auth, 'service) deferred =
  | Deferred : {
      spec :
        ('fn, 'context -> 'h, 'bw, 'b, 'out, 'ow, 'out App_effect.t, 'h, 'c) Spec.t;
      auth : 'auth -> 'context Authentication.policy;
      handler : 'service -> 'fn;
    }
      -> ('auth, 'service) deferred

let defer spec ~auth handler = Deferred { spec; auth; handler }
let defer_with_policy spec handler = Deferred { spec; auth = Fun.id; handler }
let spec (Deferred { spec; _ }) = Spec.Any spec

let bind ~auth service (Deferred { spec; auth = policy; handler }) =
  implement spec ~auth:(policy auth) (handler service)

let contramap ~auth service (Deferred { spec; auth = policy; handler }) =
  Deferred
    {
      spec;
      auth = (fun outer -> policy (auth outer));
      handler = (fun outer -> handler (service outer));
    }

let contract endpoint = endpoint.contract
let check_unique endpoints = Spec.check_unique (List.map contract endpoints)

let contracts endpoints =
  check_unique endpoints;
  List.map contract endpoints

let handle endpoint = endpoint.handle
