(** Types shared by the endpoint compiler and its builders.

    A handler receives its inputs as curried arguments: the route's path parameters and
    query/header inputs first, in route order, then the authentication context, then the
    validated body when the endpoint declares one. A handler for
    [Route.(root / "items" /: id)] on an authenticated endpoint with a body reads
    [fun id actor body -> ...]; adding [/? filters] to the route adds one argument after
    [id]. *)

type ('context, 'output) handler = 'context -> 'output App_effect.t

type ('context, 'input, 'output) body_handler =
  'context -> 'input -> 'output App_effect.t

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t
