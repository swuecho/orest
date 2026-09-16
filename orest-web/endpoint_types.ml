(** Types shared by the endpoint compiler and its builders.

    A handler sees a {!Handler_context.t} holding the authentication context, the
    decoded query and header parameters, and the validated body; the route's path
    parameters are applied as leading curried arguments before the handler runs. *)

type ('context, 'request, 'output) handler =
  ('context, 'request, unit) Handler_context.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t
