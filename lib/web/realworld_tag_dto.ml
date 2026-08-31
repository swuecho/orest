type response = { tags : string list }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "TagListResponse"]

let response tags = response_to_yojson { tags }

let response_codec =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:response
