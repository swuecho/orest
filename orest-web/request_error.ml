type malformed = { message : string; details : Validation.error list }
type t = Malformed_body of malformed | Payload_too_large | Unsupported_media_type

let malformed message = Malformed_body { message; details = [] }
