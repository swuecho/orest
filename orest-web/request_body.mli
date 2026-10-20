(** Bounded reading and decoding of JSON request bodies. *)

val default_max_json_body_bytes : int
(** 1 MiB, used when the request carries no {!val:Http.body_limit}. *)

val decode_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Http.request ->
  ('a, Request_error.t) result Lwt.t
(** Requires [Content-Type: application/json], rejects bodies over [max_bytes] (default:
    the request's limit) by [Content-Length] or while streaming, and reports JSON and
    decoder failures as [Malformed_body]. *)

val decode_optional_body :
  ?max_bytes:int ->
  (Yojson.Safe.t -> ('a, string) result) ->
  Http.request ->
  ('a option, Request_error.t) result Lwt.t
(** Like {!decode_body}, but a request without a body (no [Content-Length],
    [Content-Length: 0], or an empty body) decodes to [None]. A present body must still
    be JSON, and a body of the wrong content type is [Unsupported_media_type]. *)
