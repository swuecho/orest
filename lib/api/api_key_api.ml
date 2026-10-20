(* The machine-credential wire contract: minting, listing, and revoking API keys, one
   spec per operation, implemented in [Api_key_controller]. *)

let key_id =
  Route.param ~name:"id" ~description:"API key identifier"
    Scalar_codec.(
      map Api_key_id.of_int64 Api_key_id.to_int64 (brand ~component:"ApiKeyId" id))

let tags = [ "Machine credentials" ]

let list_api_keys () =
  Spec.get ~tags ~summary:"List API keys" ~operation_id:"listApiKeys"
    ~response:
      (Response.json ~description:"The caller's API keys" Api_key_dto.list_codec)
    ~security:Api_security.bearer.required
    Route.(root / "api" / "api-keys")

let create_api_key () =
  Spec.post ~tags ~summary:"Create an API key" ~operation_id:"createApiKey"
    ~body:Api_key_dto.create_body
    ~response:
      (Response.json ~status:`Created
         ~description:"Created API key and its one-time secret"
         Api_key_dto.create_response_codec)
    ~security:Api_security.bearer.required
    Route.(root / "api" / "api-keys")

let revoke_api_key () =
  Spec.delete ~tags ~summary:"Revoke an API key" ~operation_id:"revokeApiKey"
    ~response:(Response.json ~description:"Revoked API key" Api_key_dto.api_key_codec)
    ~security:Api_security.bearer.required
    Route.(root / "api" / "api-keys" /: key_id)
