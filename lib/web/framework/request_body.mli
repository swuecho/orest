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
