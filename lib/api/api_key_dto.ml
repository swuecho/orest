type api_key = {
  id : Id.t; [@openapi.brand "ApiKeyId"]
  name : string;
  prefix : string;
  created_at : Timestamp.t; [@key "createdAt"]
  last_used_at : Timestamp.t option; [@key "lastUsedAt"] [@default None]
  expires_at : Timestamp.t option; [@key "expiresAt"] [@default None]
  revoked_at : Timestamp.t option; [@key "revokedAt"] [@default None]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "ApiKey"]

type create_request = {
  name : string;
  expires_at : Timestamp.t option; [@key "expiresAt"] [@default None]
}
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "CreateApiKeyRequest"]

type create_response = { api_key : api_key; [@key "apiKey"] secret : string }
[@@deriving yojson, openapi_schema, response_codec]
[@@openapi.component "CreatedApiKey"]

let of_domain (key : Api_key.t) : api_key =
  {
    id = Api_key_id.to_int64 key.id;
    name = key.name;
    prefix = key.prefix;
    created_at = key.created_at;
    last_used_at = key.last_used_at;
    expires_at = key.expires_at;
    revoked_at = key.revoked_at;
  }

let validate_create (request : create_request) =
  let open Validation.Syntax in
  let+ name =
    Validation.string ~field:"name"
      [
        (Validation.nonempty, "can't be blank");
        (Validation.maximum_length 100, "is too long");
      ]
      request.name
  in
  ({ name; expires_at = request.expires_at } : create_request)

let create_body = create_request_codec |> Api_codec.Request.and_then validate_create
let api_key_codec = Api_codec.Response.contramap of_domain api_key_response

let list_codec =
  Api_codec.Response.(
    wrap ~key:"apiKeys" ~component:"ApiKeyListResponse" (list api_key_codec))

let create_response_codec =
  Api_codec.Response.contramap
    (fun ((key : Api_key.t), secret) -> { api_key = of_domain key; secret })
    create_response_response
