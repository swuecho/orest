module Sha256 = Digestif.SHA256

let base64url value =
  Base64.encode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet value

let unbase64url value =
  Base64.decode ~pad:false ~alphabet:Base64.uri_safe_alphabet value

let secure_equal left right =
  if String.length left <> String.length right then false
  else
    let difference = ref 0 in
    for index = 0 to String.length left - 1 do
      difference := !difference lor (Char.code left.[index] lxor Char.code right.[index])
    done;
    !difference = 0

let password_time_cost = 3
let password_memory_cost = 65_536
let password_parallelism = 1
let password_hash_length = 32
let password_salt_length = 16

(* Temporary verification path for hashes written before Argon2id was adopted.
   A successful login upgrades the stored value in [Realworld_user_service]. *)
let verify_legacy_password ~password encoded =
  let derive ~salt =
    let rec loop remaining value =
      if remaining = 0 then value
      else
        Sha256.digest_string (salt ^ value)
        |> Sha256.to_raw_string
        |> loop (remaining - 1)
    in
    loop 50_000 password |> base64url
  in
  match String.split_on_char '$' encoded with
  | [ salt; expected ] -> secure_equal expected (derive ~salt)
  | _ -> false

let hash_password password =
  let salt = Mirage_crypto_rng_unix.getrandom password_salt_length in
  let encoded_len =
    Argon2.encoded_len ~t_cost:password_time_cost ~m_cost:password_memory_cost
      ~parallelism:password_parallelism ~salt_len:password_salt_length
      ~hash_len:password_hash_length ~kind:Argon2.ID
  in
  match
    Argon2.hash ~t_cost:password_time_cost
      ~m_cost:password_memory_cost ~parallelism:password_parallelism
      ~pwd:password ~salt ~hash_len:password_hash_length ~encoded_len
      ~kind:Argon2.ID ~version:Argon2.VERSION_13
  with
  | Ok (_, encoded) -> encoded
  | Error error ->
      failwith ("Argon2id password hashing failed: " ^ Argon2.ErrorCodes.message error)

let verify_password ~password encoded =
  match Argon2.verify ~encoded ~pwd:password ~kind:Argon2.ID with
  | Ok matches -> matches
  | Error _ -> verify_legacy_password ~password encoded

let password_needs_rehash encoded =
  not (String.starts_with ~prefix:"$argon2id$v=19$m=65536,t=3,p=1$" encoded)

let sign ~secret value =
  Sha256.hmac_string ~key:secret value |> Sha256.to_raw_string |> base64url

let issue_token ~secret user_id =
  let header = base64url {|{"alg":"HS256","typ":"JWT"}|} in
  let expires = Int64.of_float (Unix.time () +. (7. *. 24. *. 60. *. 60.)) in
  let payload =
    `Assoc [ ("sub", `String (Int64.to_string user_id)); ("exp", `Intlit (Int64.to_string expires)) ]
    |> Yojson.Safe.to_string
    |> base64url
  in
  let unsigned = header ^ "." ^ payload in
  unsigned ^ "." ^ sign ~secret unsigned

let verify_token ~secret token =
  match String.split_on_char '.' token with
  | [ header; payload; signature ] ->
      let unsigned = header ^ "." ^ payload in
      if not (secure_equal signature (sign ~secret unsigned)) then None
      else
        (match unbase64url payload with
        | Error _ -> None
        | Ok raw ->
            (try
               match Yojson.Safe.from_string raw with
               | `Assoc fields ->
                   let subject = List.assoc_opt "sub" fields in
                   let expiration = List.assoc_opt "exp" fields in
                   let id = match subject with Some (`String value) -> Int64.of_string_opt value | _ -> None in
                   let exp =
                     match expiration with
                     | Some (`Int value) -> Some (Int64.of_int value)
                     | Some (`Intlit value) -> Int64.of_string_opt value
                     | _ -> None
                   in
                   (match id, exp with
                   | Some id, Some exp when Int64.to_float exp > Unix.time () -> Some id
                   | _ -> None)
               | _ -> None
             with Yojson.Json_error _ -> None))
  | _ -> None

let slugify title =
  let buffer = Buffer.create (String.length title) in
  let pending_dash = ref false in
  String.lowercase_ascii title
  |> String.iter (fun character ->
         if (character >= 'a' && character <= 'z') || (character >= '0' && character <= '9') then begin
           if !pending_dash && Buffer.length buffer > 0 then Buffer.add_char buffer '-';
           pending_dash := false;
           Buffer.add_char buffer character
         end else pending_dash := true);
  let slug = Buffer.contents buffer in
  if slug = "" then "article" else slug
