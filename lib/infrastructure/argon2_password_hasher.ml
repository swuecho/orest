let params : Passe.Argon2.params = { t_cost = 3; m_cost = 65_536; parallelism = 1 }

let hash password =
  match Passe.Argon2.hash ~params (New_password.to_string password) with
  | Ok hash -> Passe.hash_to_string hash |> Password_hash.of_string
  | Error error ->
      failwith
        (Format.asprintf "Argon2id password hashing failed: %a" Passe.Argon2.pp_error
           error)

let verify ~password encoded =
  let hash = Password_hash.to_string encoded |> Passe.hash_of_string in
  match Passe.Argon2.verify ~hash (Password.to_string password) with
  | Ok matches -> matches
  | Error _ -> false

let service = Password_hasher.create ~hash ~verify
