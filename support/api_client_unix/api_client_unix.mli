(** A network {!Api_client.transport} for HTTP/1.1 over a fresh TCP connection.

    One connection is opened per request and closed when the response is read, so the
    transport holds no shared state and is safe to use from concurrent fibers. Response
    framing ([Content-Length], chunked, or connection-close) is handled by
    [httpun-lwt-unix].

    Only [http://] is supported. [https://] returns a transport error rather than
    connecting insecurely: this transport has no TLS configuration, and the [lwt_ssl]
    binding available here offers no server-name indication, so silently falling back
    would be wrong. A deployment that needs TLS supplies its own
    {!Api_client.transport}, or adds a TLS-capable transport alongside this one. *)

val transport : ?timeout:float -> unit -> Api_client.transport
(** [transport ?timeout ()] is a transport that resolves the request URL's host and port
    ([80] by default for [http]), connects, sends the request, and collects the
    response. [timeout], when given, bounds the whole exchange in seconds; the
    connection is closed when it elapses. A transport-level problem, including an
    unsupported scheme, a resolution or connection failure, a timeout, or a malformed
    response, is reported as [Error diagnostic]. *)
