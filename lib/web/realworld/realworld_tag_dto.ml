let response_codec =
  Api_codec.Response.(wrap ~key:"tags" ~component:"TagListResponse" (list string))

let response = Api_codec.Response.encode response_codec
let response_openapi_schema = Api_codec.Response.schema response_codec
