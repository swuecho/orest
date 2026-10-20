(* HTTP delivery for machine credentials. A key is owned by the authenticated user and
   minted, listed, and revoked through the account area. *)

type authentication = User_id.t Authentication.policy

let endpoints ~(auth : authentication) (service : Api_key_service.t) =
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
    Endpoint.implement ~auth (Api_key_api.list_api_keys ()) list;
    Endpoint.implement ~auth (Api_key_api.create_api_key ()) create;
    Endpoint.implement ~auth (Api_key_api.revoke_api_key ()) revoke;
  ]
