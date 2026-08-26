let params : Passe.Argon2.params = { t_cost = 3; m_cost = 65_536; parallelism = 1 }

let hash password =
  match Passe.Argon2.hash ~params password with
  | Ok hash -> Passe.hash_to_string hash
  | Error error ->
      failwith
        (Format.asprintf "Argon2id password hashing failed: %a" Passe.Argon2.pp_error
           error)

let verify ~password encoded =
  let hash = Passe.hash_of_string encoded in
  match Passe.Argon2.verify ~hash password with
  | Ok matches -> matches
  | Error _ -> false

let runtime = Runtime.Password_hashing.create ~hash ~verify
