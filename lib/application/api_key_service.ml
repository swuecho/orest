open App_effect.Syntax

type t = {
  create :
    actor:User_id.t ->
    name:string ->
    expires_at:Ptime.t option ->
    (Api_key.t * string) App_effect.t;
      (** Returns the stored key and the one-time plaintext secret. *)
  list : actor:User_id.t -> Api_key.t list App_effect.t;
  revoke : actor:User_id.t -> Api_key_id.t -> Api_key.t option App_effect.t;
}

let create ~(keys : Api_key_port.t) ~(secrets : Api_key_secret.t) =
  let create ~actor ~name ~expires_at =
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
  in
  let list ~actor = keys.list_for_user actor in
  let revoke ~actor id = keys.revoke actor id in
  { create; list; revoke }
