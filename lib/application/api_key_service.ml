open App_effect.Syntax

type t = { keys : Api_key_port.t; secrets : Api_key_secret.t }

let create { keys; secrets; _ } ~actor ~name ~expires_at =
  let generated = secrets.generate () in
  let+ key =
    keys.create
      {
        user_id = actor;
        name;
        prefix = generated.prefix;
        token_hash = generated.token_hash;
        expires_at;
      }
  in
  (key, generated.secret)

let list { keys; _ } ~actor = keys.list_for_user actor
let revoke { keys; _ } ~actor id = keys.revoke actor id
