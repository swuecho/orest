open App_effect.Syntax

(* Accepts either a JWT or an API key on the same bearer credential. A credential that
   looks like a key is resolved exclusively as one, so an unknown or revoked key cannot
   fall back to a JWT interpretation. A successful key lookup refreshes last-used on a
   throttled schedule (see TouchApiKeyLastUsed). *)

let create ~(tokens : Token_service.t) ~(accounts : Account_port.t)
    ~(keys : Api_key_port.t) ~(secrets : Api_key_secret.t) =
  let account_by_id id =
    accounts.by_id id |> Application_result.required ~resource:"account"
  in
  fun credential ->
    if secrets.is_key credential then
      let* found = keys.find_active_by_hash (secrets.hash credential) in
      match found with
      | None -> App_effect.fail App_error.Unauthorized
      | Some key ->
          let* account = account_by_id key.user_id in
          let* () = keys.touch_last_used key.id in
          App_effect.return account
    else
      match tokens.verify credential with
      | None -> App_effect.fail App_error.Unauthorized
      | Some id -> account_by_id id
