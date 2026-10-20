(* HTTP delivery for machine credentials. A key is owned by the authenticated user and
   minted, listed, and revoked through the account area. *)

type authentication = User_id.t Authentication.policy

let key_id =
  Route.param ~name:"id" ~description:"API key identifier"
    Scalar_codec.(
      map Api_key_id.of_int64 Api_key_id.to_int64 (brand ~component:"ApiKeyId" id))

let endpoints ~(auth : authentication) (service : Api_key_service.t) =
  let tags = [ "Machine credentials" ] in
  let list actor () = Api_key_service.list service ~actor in
  let create actor (body : Api_key_dto.create_request) =
    Api_key_service.create service ~actor ~name:body.name ~expires_at:body.expires_at
  in
  let revoke id actor () =
    let open App_effect.Syntax in
    let* found = Api_key_service.revoke service ~actor id in
    match found with
    | Some key -> App_effect.return key
    | None -> App_effect.fail (App_error.Not_found "api_key")
  in
  [
    Endpoint.implement ~auth
      (Spec.get ~tags ~summary:"List API keys" ~operation_id:"listApiKeys"
         ~response:
           (Response.json ~description:"The caller's API keys" Api_key_dto.list_codec)
         ~security:(Authentication.security auth)
         Route.(root / "api" / "api-keys"))
      list;
    Endpoint.implement ~auth
      (Spec.post ~tags ~summary:"Create an API key" ~operation_id:"createApiKey"
         ~body:Api_key_dto.create_body
         ~response:
           (Response.json ~status:`Created
              ~description:"Created API key and its one-time secret"
              Api_key_dto.create_response_codec)
         ~security:(Authentication.security auth)
         Route.(root / "api" / "api-keys"))
      create;
    Endpoint.implement ~auth
      (Spec.delete ~tags ~summary:"Revoke an API key" ~operation_id:"revokeApiKey"
         ~response:
           (Response.json ~description:"Revoked API key" Api_key_dto.api_key_codec)
         ~security:(Authentication.security auth)
         Route.(root / "api" / "api-keys" /: key_id))
      revoke;
  ]
