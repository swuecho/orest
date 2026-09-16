let params : Passe.Argon2.params = { t_cost = 3; m_cost = 65_536; parallelism = 1 }

let hash password =
  match Passe.Argon2.hash ~params password with
  | Ok hash -> Passe.hash_to_string hash
  | Error error ->
      (* hygiene: allow — Argon2 hashing failure is unrecoverable, so there is no
         value to return. *)
      failwith
        (Format.asprintf "Argon2id password hashing failed: %a" Passe.Argon2.pp_error
           error)

let verify ~password encoded =
  match Passe.hash_of_string encoded with
  | exception _ -> false
  | hash -> (
      match Passe.Argon2.verify ~hash password with
      | Ok matches -> matches
      | Error _ -> false)
