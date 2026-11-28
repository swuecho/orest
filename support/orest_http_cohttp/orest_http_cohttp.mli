(** HTTP/1.1 server backend over [cohttp-lwt-unix] for {!Orest_web.Http.handler}.

    Isolates the wire server behind a single {!serve} entry point, supporting explicit
    interface binding, optional [SO_REUSEPORT] for multi-process scaling on Linux,
    pull-stream request bodies, flushed chunked/SSE response streaming, and graceful
    listener shutdown. *)

val serve :
  ?reuse_port:bool ->
  ?backlog:int ->
  ?on_listen:(int -> unit) ->
  interface:string ->
  port:int ->
  stop:unit Lwt.t ->
  Orest_web.Http.handler ->
  unit Lwt.t
(** Binds a TCP socket on [interface:port] and serves [handler] until [stop] resolves.
    When [reuse_port] is [true] (default [false]), sets [Unix.SO_REUSEPORT] before
    binding so multiple OS processes can share the same address and port. [on_listen] is
    called once the socket is bound and listening, with the actual bound port (useful
    when [port = 0] in tests). *)
