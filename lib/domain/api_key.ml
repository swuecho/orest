(* A machine credential owned by a user. The secret itself is never stored: only its
   SHA-256 [token_hash] and a short [prefix] for display. A key authenticates as its
   owning user, so authorization reuses the ordinary team/project role matrix. *)

type t = {
  id : Api_key_id.t;
  user_id : User_id.t;
  name : string;
  prefix : string;
  created_at : Ptime.t;
  last_used_at : Ptime.t option;
  expires_at : Ptime.t option;
  revoked_at : Ptime.t option;
}

let is_active ~now (key : t) =
  key.revoked_at = None
  &&
  match key.expires_at with
  | None -> true
  | Some expires -> Ptime.is_later expires ~than:now
