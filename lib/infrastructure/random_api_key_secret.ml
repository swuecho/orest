(* CSPRNG-backed machine credentials. The 32 random bytes come straight from the OS
   (getentropy/getrandom via mirage-crypto-rng.unix), so no RNG state has to be seeded. *)

let key_prefix = "osk_"
let display_prefix_length = 10
let hash secret = Digestif.SHA256.(to_hex (digest_string secret))

let generate () : Api_key_secret.generated =
  let random =
    Base64.encode_exn ~pad:false ~alphabet:Base64.uri_safe_alphabet
      (Mirage_crypto_rng_unix.getrandom 32)
  in
  let secret = key_prefix ^ random in
  {
    secret;
    prefix = String.sub secret 0 display_prefix_length;
    token_hash = hash secret;
  }

let create () : Api_key_secret.t =
  {
    generate;
    hash;
    is_key = (fun value -> String.starts_with ~prefix:key_prefix value);
  }
