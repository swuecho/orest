type t =
  | Malformed_body of string
  | Payload_too_large
  | Unsupported_media_type

