(** Bounded reading and decoding of JSON request bodies. *)

val default_max_json_body_bytes : int
(** 1 MiB, used when {!limit_json_body} is not installed. *)

val limit_json_body : max_bytes:int -> Dream.middleware
(** Records the body limit on every request, so the configured value reaches every
    endpoint without being threaded through the builders. *)

val decode_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Dream.request ->
  ('a, Request_error.t) result Lwt.t
(** Requires [Content-Type: application/json], rejects bodies over [max_bytes] (default:
    the installed limit) by [Content-Length] or while streaming, and reports JSON and
    decoder failures as [Malformed_body]. *)

val decode_optional_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Dream.request ->
  ('a option, Request_error.t) result Lwt.t
(** Like {!decode_body}, but a request without a body (no [Content-Length],
    [Content-Length: 0], or an empty body) decodes to [None]. A present body must still
    be JSON, and a body of the wrong content type is [Unsupported_media_type]. *)
