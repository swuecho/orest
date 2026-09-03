let hash password =
  Argon2id.hash (New_password.to_string password) |> Password_hash.of_string

let verify ~password encoded =
  Argon2id.verify ~password:(Password.to_string password)
    (Password_hash.to_string encoded)

let service = Password_hasher.create ~hash ~verify
