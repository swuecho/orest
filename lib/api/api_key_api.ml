(* The machine-credential wire contract: minting, listing, and revoking API keys, one
   spec per operation, implemented in [Api_key_controller]. *)

let key_id =
  Route.param ~name:"id" ~description:"API key identifier"
    (Scalar_codec.branded_id ~component:"ApiKeyId" ~of_int64:Api_key_id.of_int64
       ~to_int64:Api_key_id.to_int64)

module Api = Spec.Scope (struct
  include Spec.Defaults

  let tags = [ "Machine credentials" ]
  let security = Api_security.bearer.required
  let scope route = Route.scope Route.(root / "api" / "api-keys") route
end)

let list_api_keys () =
  Api.get ~summary:"List API keys" ~operation_id:"listApiKeys"
    ~response:
      (Response.json ~description:"The caller's API keys" Api_key_dto.list_codec)
    Route.root

let create_api_key () =
  Api.post ~summary:"Create an API key" ~operation_id:"createApiKey"
    ~body:Api_key_dto.create_body
    ~response:
      (Response.json ~status:`Created
         ~description:"Created API key and its one-time secret"
         Api_key_dto.create_response_codec)
    Route.root

let revoke_api_key () =
  Api.delete ~summary:"Revoke an API key" ~operation_id:"revokeApiKey"
    ~response:(Response.json ~description:"Revoked API key" Api_key_dto.api_key_codec)
    Route.(root /: key_id)
