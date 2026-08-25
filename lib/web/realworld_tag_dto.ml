type response = { tags : string list }
[@@deriving to_yojson, openapi_schema]

let response tags = response_to_yojson { tags }
