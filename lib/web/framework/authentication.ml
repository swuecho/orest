type 'principal authenticate = string -> 'principal App_effect.t
type 'principal authenticated = { principal : 'principal; encoded_token : string }

type 'context policy = {
  security : Api_contract.security;
  resolve : Dream.request -> 'context App_effect.t;
}

(* RFC 7235 makes the auth-scheme token case-insensitive and allows more than one space
   before the credentials. *)
let request_token ~scheme request =
  match Dream.header request "Authorization" with
  | None -> None
  | Some value -> (
      match String.index_opt value ' ' with
      | Some space
        when String.equal
               (String.lowercase_ascii (String.sub value 0 space))
               (String.lowercase_ascii scheme) -> (
          let rest = String.sub value (space + 1) (String.length value - space - 1) in
          match String.trim rest with "" -> None | credential -> Some credential)
      | _ -> None)

let public =
  {
    security = Api_contract.No_security;
    resolve = (fun _request -> App_effect.return ());
  }

let authenticate_token authenticate encoded_token =
  authenticate encoded_token
  |> App_effect.map (fun principal -> { principal; encoded_token })

let optional ~scheme authenticate =
  let resolve request =
    match request_token ~scheme request with
    | None -> App_effect.return None
    | Some encoded_token ->
        authenticate_token authenticate encoded_token |> App_effect.map Option.some
  in
  { security = Api_contract.Optional_token; resolve }

let required ~scheme authenticate =
  let resolve request =
    match request_token ~scheme request with
    | None -> App_effect.fail App_error.Missing_token
    | Some encoded_token -> authenticate_token authenticate encoded_token
  in
  { security = Api_contract.Required_token; resolve }

type 'principal scheme = {
  optional : 'principal authenticated option policy;
  required : 'principal authenticated policy;
}

let scheme ~scheme authenticate =
  { optional = optional ~scheme authenticate; required = required ~scheme authenticate }

let security policy = policy.security
let resolve policy = policy.resolve
let principal authenticated = authenticated.principal
let encoded_token authenticated = authenticated.encoded_token
