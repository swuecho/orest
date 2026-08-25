type response = { status : string }
[@@deriving to_yojson, openapi_schema]

let json status = response_to_yojson { status }
