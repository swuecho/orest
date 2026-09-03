module Sha256 = Digestif.SHA256

type header = { alg : string; typ : string } [@@deriving to_yojson]
type payload = { sub : string; exp : int64 } [@@deriving yojson]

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

let sign ~secret value =
  Sha256.hmac_string ~key:secret value |> Sha256.to_raw_string |> base64url

let issue ~now ~lifetime ~secret user_id =
  let header =
    header_to_yojson { alg = "HS256"; typ = "JWT" }
    |> Yojson.Safe.to_string |> base64url
  in
  let expires = Int64.of_float (now () +. lifetime) in
  let payload =
    payload_to_yojson
      { sub = User_id.to_int64 user_id |> Int64.to_string; exp = expires }
    |> Yojson.Safe.to_string |> base64url
  in
  let unsigned = header ^ "." ^ payload in
  unsigned ^ "." ^ sign ~secret unsigned

let verify ~now ~secret token =
  match String.split_on_char '.' token with
  | [ header; payload; signature ] -> (
      let unsigned = header ^ "." ^ payload in
      if not (secure_equal signature (sign ~secret unsigned)) then None
      else
        match unbase64url payload with
        | Error _ -> None
        | Ok raw -> (
            try
              match Yojson.Safe.from_string raw |> payload_of_yojson with
              | Ok payload when Int64.to_float payload.exp > now () ->
                  Int64.of_string_opt payload.sub |> Option.map User_id.of_int64
              | Ok _ | Error _ -> None
            with Yojson.Json_error _ -> None))
  | _ -> None

let create ~now ~secret ~lifetime =
  Token_service.create
    ~issue:(issue ~now ~lifetime ~secret)
    ~verify:(verify ~now ~secret)
