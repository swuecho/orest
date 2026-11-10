(* HTTP delivery for machine credentials. A key is owned by the authenticated user and
   minted, listed, and revoked through the account area. *)

type authentication = User_id.t Authentication.policy

let endpoints () : (authentication, Api_key_service.t) Endpoint.deferred list =
  let list service actor () = Api_key_service.list service ~actor in
  let create service actor (body : Api_key_dto.create_request) =
    Api_key_service.create service ~actor ~name:body.name ~expires_at:body.expires_at
  in
  let revoke service id actor () =
    let open App_effect.Syntax in
    let* found = Api_key_service.revoke service ~actor id in
    match found with
    | Some key -> App_effect.return key
    | None -> App_effect.fail (App_error.Not_found "api_key")
  in
  [
    Endpoint.defer ~auth:Fun.id (Api_key_api.list_api_keys ()) list;
    Endpoint.defer ~auth:Fun.id (Api_key_api.create_api_key ()) create;
    Endpoint.defer ~auth:Fun.id (Api_key_api.revoke_api_key ()) revoke;
  ]
