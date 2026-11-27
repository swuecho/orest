(* The only module where a Dream request becomes an [Http.request] and an
   [Http.response] becomes a Dream response. *)

open Lwt.Syntax

let json_body_limit : int Dream.field =
  Dream.new_field ~name:"json_body_limit" ~show_value:string_of_int ()

let streamed_field : unit Dream.field = Dream.new_field ~name:"streamed" ()
let streamed response = Option.is_some (Dream.field response streamed_field)

let limit_json_body ~max_bytes inner request =
  Dream.set_field request json_body_limit max_bytes;
  inner request

let idempotency_field : Idempotency.store Dream.field =
  Dream.new_field ~name:"idempotency" ()

let idempotency_store store inner request =
  Dream.set_field request idempotency_field store;
  inner request

let body request =
  let stream = Dream.body_stream request in
  { Http.read = (fun () -> Dream.read stream); close = (fun () -> Dream.close stream) }

let meth request : Http.meth =
  match Dream.method_ request with
  | (`GET | `POST | `PUT | `PATCH | `DELETE | `HEAD | `OPTIONS) as meth -> meth
  | (`CONNECT | `TRACE) as meth -> `Other (Dream.method_to_string meth)
  | `Method name -> `Other name

let http_request ?(path_params = []) request =
  Http.request ~meth:(meth request) ~target:(Dream.target request)
    ~client:(Dream.client request) ~headers:(Dream.all_headers request)
    ~query:(Dream.all_queries request) ~path_params
    ?request_id:(Request_id.current request)
    ?body_limit:(Dream.field request json_body_limit)
    ?idempotency:(Dream.field request idempotency_field)
    ~body:(body request) ()

(* Every header is added, never set, so a repeated name such as [Set-Cookie] reaches
   the client as separate header lines. A streamed body is written chunk by chunk, each
   flushed so it reaches the client when it is written. A client that leaves makes a
   write fail, which ends the stream; that is its normal end, not an error. *)
let dream_response (response : Http.response) =
  match response.stream with
  | None ->
      let dream = Dream.response ~status:response.status response.body in
      List.iter
        (fun (name, value) -> Dream.add_header dream name value)
        response.headers;
      Lwt.return dream
  | Some produce ->
      let+ dream =
        Dream.stream ~status:response.status ~headers:response.headers (fun stream ->
            let write chunk =
              let* () = Dream.write stream chunk in
              Dream.flush stream
            in
            Lwt.catch
              (fun () -> produce write)
              (function
                | Lwt.Canceled | Unix.Unix_error ((Unix.EPIPE | Unix.ECONNRESET), _, _)
                  ->
                    Lwt.return_unit
                | exn ->
                    Dream.error (fun log ->
                        log "stream producer failed: %s" (Printexc.to_string exn));
                    Lwt.return_unit))
      in
      Dream.set_field dream streamed_field ();
      dream

(* A handler called without a router has no matched parameters. Leaving one out lets the
   route report it as missing instead of Dream raising outside the endpoint's
   exception boundary. *)
let matched_parameters names request =
  List.filter_map
    (fun name ->
      match Dream.param request name with
      | value -> Some (name, value)
      | exception Failure _ -> None)
    names

let handler endpoint =
  let contract = Endpoint.contract endpoint in
  let names =
    List.filter_map
      (fun (parameter : Api_contract.parameter) ->
        match parameter.location with
        | `Path -> Some parameter.name
        | `Query | `Header -> None)
      contract.parameters
  in
  fun request ->
    Endpoint_operation.set request ~operation_id:contract.operation_id
      ~route:contract.path;
    let path_params = matched_parameters names request in
    let* response = Endpoint.handle endpoint (http_request ~path_params request) in
    dream_response response

let route endpoint =
  let contract = Endpoint.contract endpoint in
  let handler = handler endpoint in
  match contract.meth with
  | `GET -> Dream.get contract.path handler
  | `POST -> Dream.post contract.path handler
  | `PUT -> Dream.put contract.path handler
  | `PATCH -> Dream.patch contract.path handler
  | `DELETE -> Dream.delete contract.path handler

let routes endpoints =
  Endpoint.check_unique endpoints;
  List.map route endpoints

let respond_error policy request error =
  dream_response (Error_policy.respond_error policy (http_request request) error)

let guard policy ~component ~operation handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          respond_error policy request
            (App_error.infrastructure_failure ~component ~operation
               ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)))

let method_of_string = function
  | "GET" -> Some `GET
  | "POST" -> Some `POST
  | "PUT" -> Some `PUT
  | "PATCH" -> Some `PATCH
  | "DELETE" -> Some `DELETE
  | "HEAD" -> Some `HEAD
  | "OPTIONS" -> Some `OPTIONS
  | _ -> None

let transport handler (request : Api_client.request) =
  match method_of_string request.method_ with
  | None -> Lwt.return (Error ("unsupported method " ^ request.method_))
  | Some method_ ->
      let uri = Uri.of_string request.url in
      let target = match Uri.path_and_query uri with "" -> "/" | target -> target in
      let has_host =
        List.exists
          (fun (name, _) -> String.equal (String.lowercase_ascii name) "host")
          request.headers
      in
      let headers =
        if has_host then request.headers
        else ("Host", Uri.host_with_default uri) :: request.headers
      in
      let* response =
        handler
          (Dream.request ~method_ ~target ~headers
             (Option.value request.body ~default:""))
      in
      let+ body = Dream.body response in
      Ok
        {
          Api_client.status = Dream.status_to_int (Dream.status response);
          headers = Dream.all_headers response;
          body;
        }
