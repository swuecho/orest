(* HTTP/1.1 transport for {!Api_client}. httpun-lwt-unix performs the connection
   machinery and response framing; this module only maps an [Api_client.request] to an
   httpun request, collects the response body, and maps failures to a diagnostic
   string. Each call uses its own connection, so there is no pool to keep consistent
   and cancellation cannot leave a shared connection in a bad state. *)

(* [Httpun.Method.of_string] maps PATCH (RFC 5789, not in httpun's [standard] set) to
   [`Other "PATCH"], which is exactly the HTTP method to send. *)
let method_of_string = Httpun.Method.of_string
let target uri = match Uri.path_and_query uri with "" -> "/" | target -> target

let error_message : Httpun.Client_connection.error -> string = function
  | `Malformed_response message -> "malformed response: " ^ message
  | `Invalid_response_body_length _ -> "invalid response body length"
  | `Exn exn -> "exception: " ^ Printexc.to_string exn

let request_of uri (request : Api_client.request) =
  let framing =
    [ ("host", Uri.host_with_default uri); ("connection", "close") ]
    @
    match request.body with
    | Some body -> [ ("content-length", string_of_int (String.length body)) ]
    | None -> []
  in
  let headers = Httpun.Headers.of_list (framing @ request.headers) in
  Httpun.Request.create ~headers (method_of_string request.method_) (target uri)

let close socket =
  Lwt.catch (fun () -> Lwt_unix.close socket) (fun _ -> Lwt.return_unit)

let connect host port =
  let open Lwt.Syntax in
  let* addresses =
    Lwt_unix.getaddrinfo host (string_of_int port) [ Unix.(AI_SOCKTYPE SOCK_STREAM) ]
  in
  let rec attempt = function
    | [] -> Lwt.fail (Failure (Printf.sprintf "cannot connect to %s:%d" host port))
    | (address : Unix.addr_info) :: rest ->
        let socket =
          Lwt_unix.socket address.ai_family address.ai_socktype address.ai_protocol
        in
        Lwt.catch
          (fun () ->
            let* () = Lwt_unix.connect socket address.ai_addr in
            Lwt.return socket)
          (fun _ ->
            let* () = close socket in
            attempt rest)
  in
  attempt addresses

(* The response body arrives in chunks; the handler collects them and wakes [finished]
   once, on EOF or on the transport error. [delivered] guards against a transport that
   reports both. *)
let exchange socket uri request =
  let finished, notify = Lwt.wait () in
  let delivered = ref false in
  let deliver value =
    if not !delivered then (
      delivered := true;
      Lwt.wakeup_later notify value)
  in
  let buffer = Buffer.create 1024 in
  let response_handler (response : Httpun.Response.t) (body : Httpun.Body.Reader.t) =
    let status = Httpun.Status.to_code response.status in
    let headers = Httpun.Headers.to_list response.headers in
    let rec on_read bigstring ~off ~len =
      Buffer.add_string buffer (Bigstringaf.substring bigstring ~off ~len);
      Httpun.Body.Reader.schedule_read body ~on_eof ~on_read
    and on_eof () =
      deliver
        (Ok
           ({ Api_client.status; headers; body = Buffer.contents buffer }
             : Api_client.response))
    in
    Httpun.Body.Reader.schedule_read body ~on_eof ~on_read
  in
  let error_handler error = deliver (Error (error_message error)) in
  let open Lwt.Syntax in
  let* connection = Httpun_lwt_unix.Client.create_connection socket in
  Lwt.finalize
    (fun () ->
      let writer =
        Httpun_lwt_unix.Client.request connection (request_of uri request)
          ~error_handler ~response_handler
      in
      (match request.body with
      | Some body -> Httpun.Body.Writer.write_string writer body
      | None -> ());
      Httpun.Body.Writer.close writer;
      finished)
    (fun () -> Httpun_lwt_unix.Client.shutdown connection)

let perform request =
  let uri = Uri.of_string request.Api_client.url in
  match Uri.scheme uri with
  | Some "http" ->
      let host = Uri.host_with_default uri in
      let port = Option.value (Uri.port uri) ~default:80 in
      Lwt.catch
        (fun () ->
          let open Lwt.Syntax in
          let* socket = connect host port in
          Lwt.finalize (fun () -> exchange socket uri request) (fun () -> close socket))
        (fun exn -> Lwt.return (Error (Printexc.to_string exn)))
  | Some scheme ->
      Lwt.return
        (Error
           (Printf.sprintf "Api_client_unix.transport supports http:// only, not %s://"
              scheme))
  | None -> Lwt.return (Error "the request URL has no scheme")

let transport ?timeout () request =
  let operation = perform request in
  match timeout with
  | None -> operation
  | Some seconds ->
      Lwt.pick
        [
          operation;
          Lwt.map
            (fun () -> Error (Printf.sprintf "transport timed out after %.3fs" seconds))
            (Lwt_unix.sleep seconds);
        ]
