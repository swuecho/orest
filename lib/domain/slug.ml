type t = string

let normalize title =
  let buffer = Buffer.create (String.length title) in
  let pending_dash = ref false in
  String.lowercase_ascii title
  |> String.iter (fun character ->
       if (character >= 'a' && character <= 'z')
          || (character >= '0' && character <= '9') then begin
         if !pending_dash && Buffer.length buffer > 0 then Buffer.add_char buffer '-';
         pending_dash := false;
         Buffer.add_char buffer character
       end else pending_dash := true);
  let slug = Buffer.contents buffer in
  if slug = "" then "article" else slug

let generate ~title =
  let suffix = Mirage_crypto_rng_unix.getrandom 4 |> Hex.of_string |> Hex.show in
  normalize title ^ "-" ^ suffix

let of_title title = normalize title

let parse value =
  let value = String.trim value in
  if value = "" then Error "can't be blank" else Ok value

let to_string value = value
