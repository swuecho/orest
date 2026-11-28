(* Standalone HTTP/1.1 server over cohttp-lwt-unix. Every Cohttp and Conduit type stays
   inside this module; callers see only plain request/response records. *)

open Lwt.Syntax

let log_src = Logs.Src.create "orest.http.cohttp"

type body = { read : unit -> string option Lwt.t; close : unit -> unit Lwt.t }
type stream = (string -> unit Lwt.t) -> unit Lwt.t

type request = {
  meth : string;
  target : string;
  client : string option;
  headers : (string * string) list;
  query : (string * string) list;
  body : body;
}

type response = {
  status : int;
  headers : (string * string) list;
  body : string;
  stream : stream option;
}

let resolve_interface interface =
  match Unix.inet_addr_of_string interface with
  | addr -> addr
  | exception Failure _ -> (
      match Unix.getaddrinfo interface "" [ Unix.AI_SOCKTYPE Unix.SOCK_STREAM ] with
      | { Unix.ai_addr = Unix.ADDR_INET (addr, _); _ } :: _ -> addr
      | _ ->
          invalid_arg
            (Printf.sprintf "Orest_http_cohttp.serve: invalid interface %S" interface))

let bind_socket ~reuse_port ~backlog ~interface ~port =
  let addr = resolve_interface interface in
  let sockaddr = Unix.ADDR_INET (addr, port) in
  let domain = Unix.domain_of_sockaddr sockaddr in
  let fd = Lwt_unix.socket domain Unix.SOCK_STREAM 0 in
  Lwt.catch
    (fun () ->
      Lwt_unix.setsockopt fd Unix.SO_REUSEADDR true;
      if reuse_port then Lwt_unix.setsockopt fd Unix.SO_REUSEPORT true;
      let+ () = Lwt_unix.bind fd sockaddr in
      Lwt_unix.listen fd backlog;
      let bound_port =
        match Lwt_unix.getsockname fd with
        | Unix.ADDR_INET (_, p) -> p
        | Unix.ADDR_UNIX _ -> port
      in
      (fd, bound_port))
    (fun exn ->
      let* () = Lwt_unix.close fd in
      Lwt.fail exn)

let peer_of_flow = function
  | Conduit_lwt_unix.TCP { ip; port; _ } -> (
      match ip with
      | Ipaddr.V4 v4 -> Some (Printf.sprintf "%s:%d" (Ipaddr.V4.to_string v4) port)
      | Ipaddr.V6 v6 -> Some (Printf.sprintf "[%s]:%d" (Ipaddr.V6.to_string v6) port))
  | _ -> None

let query_of_uri uri =
  Uri.query uri
  |> List.concat_map (fun (name, values) ->
      match values with
      | [] -> [ (name, "") ]
      | values -> List.map (fun value -> (name, value)) values)

let request_of_cohttp flow req body =
  let uri = Cohttp.Request.uri req in
  let target = match Uri.path_and_query uri with "" -> "/" | target -> target in
  let meth = Cohttp.Request.meth req |> Cohttp.Code.string_of_method in
  let headers = Cohttp.Header.to_list (Cohttp.Request.headers req) in
  let query = query_of_uri uri in
  let client = peer_of_flow flow in
  let stream = Cohttp_lwt.Body.to_stream body in
  let http_body =
    { read = (fun () -> Lwt_stream.get stream); close = (fun () -> Lwt.return_unit) }
  in
  { meth; target; client; headers; query; body = http_body }

let respond_cohttp (response : response) =
  let status = Cohttp.Code.status_of_code response.status in
  let headers = Cohttp.Header.of_list response.headers in
  match response.stream with
  | None ->
      Cohttp_lwt_unix.Server.respond ~headers ~status
        ~body:(Cohttp_lwt.Body.of_string response.body)
        ()
  | Some produce ->
      let stream, push = Lwt_stream.create () in
      let closed = ref false in
      let write chunk =
        if !closed then Lwt.fail (Unix.Unix_error (Unix.EPIPE, "write", ""))
        else (
          push (Some chunk);
          Lwt.pause ())
      in
      Lwt.async (fun () ->
          Lwt.finalize
            (fun () ->
              Lwt.catch
                (fun () -> produce write)
                (function
                  | Lwt.Canceled | Unix.Unix_error ((Unix.EPIPE | Unix.ECONNRESET), _, _)
                    ->
                      Lwt.return_unit
                  | exn ->
                      Logs.err ~src:log_src (fun log ->
                          log "stream producer failed: %s" (Printexc.to_string exn));
                      Lwt.return_unit))
            (fun () ->
              closed := true;
              push None;
              Lwt.return_unit));
      Cohttp_lwt_unix.Server.respond ~headers ~status
        ~body:(Cohttp_lwt.Body.of_stream stream)
        ()

let serve ?(reuse_port = false) ?(backlog = 128) ?(on_listen = ignore) ~interface ~port
    ~stop handler =
  let* fd, bound_port = bind_socket ~reuse_port ~backlog ~interface ~port in
  on_listen bound_port;
  let callback (flow, _conn_id) req body =
    let request = request_of_cohttp flow req body in
    let* response = handler request in
    respond_cohttp response
  in
  let server = Cohttp_lwt_unix.Server.make ~callback () in
  let on_exn = function
    | Unix.Unix_error ((Unix.EPIPE | Unix.ECONNRESET), _, _) | Lwt.Canceled -> ()
    | exn ->
        Logs.err ~src:log_src (fun log ->
            log "connection error: %s" (Printexc.to_string exn))
  in
  Cohttp_lwt_unix.Server.create ~stop ~on_exn ~mode:(`TCP (`Socket fd)) server
