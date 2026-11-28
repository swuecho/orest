(** Bounded reading and decoding of JSON and HTML form request bodies.

    Every reader enforces the same limit: [max_bytes] when given (an endpoint's own
    [max_body_bytes]), otherwise the request's {!val:Http.body_limit} (the server's
    configured limit), otherwise {!default_max_json_body_bytes}. A body over the limit
    is rejected by its [Content-Length] before it is read, and while streaming when the
    length is not declared. A body of another content type is [Unsupported_media_type];
    one that does not parse or decode is [Malformed_body]. *)

val default_max_json_body_bytes : int
(** 1 MiB, used when neither the endpoint nor the request sets a limit. *)

val body_limit_for : ?max_bytes:int -> Http.request -> int
(** The limit a body is read under: [max_bytes] when given, else the server's configured
    limit, else {!default_max_json_body_bytes}. *)

val read_body : max_bytes:int -> Http.request -> (string, Request_error.t) result Lwt.t
(** The whole body, or [Payload_too_large] as soon as it exceeds [max_bytes]. *)

val decode_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Http.request ->
  ('a, Request_error.t) result Lwt.t
(** Requires [Content-Type: application/json] and decodes the JSON body. *)

val decode_optional_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Http.request ->
  ('a option, Request_error.t) result Lwt.t
(** Like {!decode_body}, but a request without a body (no [Content-Length],
    [Content-Length: 0], or an empty body) decodes to [None]. A present body must still
    be JSON, and a body of the wrong content type is [Unsupported_media_type]. *)

val decode_form :
  ?max_bytes:int ->
  (Form_data.t -> ('a, string) result) ->
  Http.request ->
  ('a, Request_error.t) result Lwt.t
(** Requires [application/x-www-form-urlencoded] or [multipart/form-data] (with its
    [boundary] parameter) and decodes the parsed {!Form_data.t}. *)

val decode_optional_form :
  ?max_bytes:int ->
  (Form_data.t -> ('a, string) result) ->
  Http.request ->
  ('a option, Request_error.t) result Lwt.t
(** {!decode_form} with {!decode_optional_body}'s treatment of an absent body. *)
