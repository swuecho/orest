(** Types shared by the endpoint compiler and its builders.

    A handler receives its inputs as curried arguments: the authentication context
    first, then the validated body when the endpoint declares one, then the decoded
    query and header parameters. The route's path parameters are applied ahead of all of
    them, so a handler for [Route.(root / "items" /: id)] on an authenticated endpoint
    with a body reads [fun id actor body _params -> ...].

    Parameters arrive as a [Lazy.t]. They are parsed and validated before the handler
    runs — a bad parameter is answered without ever reaching it — and only the
    successful value is deferred. The deferral is what lets an endpoint that declares no
    [~request] omit it entirely: the builder's default is the polymorphic
    {!Request_decoder.no_input}, which has no value to produce, and a handler that
    ignores the argument never asks for one. *)

type ('context, 'request, 'output) handler =
  'context -> 'request Lazy.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  'context -> 'input -> 'request Lazy.t -> 'output App_effect.t

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t
