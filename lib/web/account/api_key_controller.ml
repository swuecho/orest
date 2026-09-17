(* HTTP delivery for machine credentials. A key is owned by the authenticated user and
   minted, listed, and revoked through the account area. *)

type authentication = Account.t Authentication.scheme

let key_id =
  Route.param ~name:"id" ~description:"API key identifier"
    Request_decoder.Codec.(map Api_key_id.of_int64 (brand ~component:"ApiKeyId" id))

let endpoints ~(auth : authentication) (service : Api_key_service.t) =
  let group = Group.make ~prefix:[ "api" ] ~tags:[ "Machine credentials" ] () in
  let module Api = Endpoint.Controller.Make (struct
    type context = User_id.t

    let auth =
      Authentication.map
        (fun authenticated -> (Authentication.principal authenticated : Account.t).id)
        auth.required

    let group = Some group
  end) in
  let list actor _ = service.list ~actor in
  let create actor (body : Api_key_dto.create_request) _ =
    service.create ~actor ~name:body.name ~expires_at:body.expires_at
  in
  let revoke id actor _ =
    let open App_effect.Syntax in
    let* found = service.revoke ~actor id in
    match found with
    | Some key -> App_effect.return key
    | None -> App_effect.fail (App_error.Not_found "api_key")
  in
  [
    Api.get
      Route.(root / "api-keys")
      list ~summary:"List API keys" ~operation_id:"listApiKeys"
      ~response:
        (Response.json ~description:"The caller's API keys"
           Api_key_dto.list_codec);
    Api.post
      Route.(root / "api-keys")
      create ~summary:"Create an API key" ~operation_id:"createApiKey"
      ~body:Api_key_dto.create_body
      ~response:
        (Response.json ~status:`Created
           ~description:"Created API key and its one-time secret"
           Api_key_dto.create_response_codec);
    Api.delete
      Route.(root / "api-keys" /: key_id)
      revoke ~summary:"Revoke an API key" ~operation_id:"revokeApiKey"
      ~response:
        (Response.json ~description:"Revoked API key" Api_key_dto.api_key_codec);
  ]

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes
