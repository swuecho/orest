(** One HTTP exchange for a client: a request, its response, and the transport that
    performs it.

    A typed client ([Orest_web_client.Client]) builds a {!request} from an endpoint spec
    and interprets the {!response}; a {!transport} carries it. [Api_client_unix]
    provides a network transport, and [Orest_web_testing.Http_harness.transport] runs an
    exchange in-process against an [Orest_web.Http.handler], so the same client code
    serves a test and a deployment. This module depends on no server and no client
    implementation, so either side can name the types. *)

type request = {
  method_ : string;  (** Upper-case HTTP method, such as ["GET"]. *)
  url : string;  (** The absolute URL, query string included. *)
  headers : (string * string) list;
  body : string option;
}

type response = { status : int; headers : (string * string) list; body : string }

type transport = request -> (response, string) result Lwt.t
(** Performs one exchange. A transport reports a transport-level problem as [Error] with
    a private diagnostic; an HTTP error status is a successful exchange, interpreted by
    the client. *)
