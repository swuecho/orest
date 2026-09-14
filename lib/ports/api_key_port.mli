(** Persistence for machine credentials. *)

type new_key = {
  user_id : User_id.t;
  name : string;
  prefix : string;
  token_hash : string;
  expires_at : Ptime.t option;
}

type t = {
  create : new_key -> Api_key.t App_effect.t;
  list_for_user : User_id.t -> Api_key.t list App_effect.t;
  find_active_by_hash : string -> Api_key.t option App_effect.t;
      (** The key whose hash matches and which is neither revoked nor expired. *)
  revoke : User_id.t -> Api_key_id.t -> Api_key.t option App_effect.t;
      (** Only revokes a key owned by the user; [None] when it is unknown or already
          revoked. *)
  touch_last_used : Api_key_id.t -> unit App_effect.t;
}
