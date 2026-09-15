type t = Ptime.t

let to_string value = Ptime.to_rfc3339 ~frac_s:6 value
let to_yojson value = `String (to_string value)

let of_yojson = function
  | `String value -> (
      match Ptime.of_rfc3339 value with
      | Ok (time, _, _) -> Ok time
      | Error _ -> Error "expected an RFC 3339 timestamp")
  | _ -> Error "expected an RFC 3339 timestamp"

let t_openapi_schema =
  Openapi_schema_runtime.with_format "date-time" (`Assoc [ ("type", `String "string") ])
