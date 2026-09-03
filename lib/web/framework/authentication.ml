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

let security_scheme ?name ?description scheme : Api_contract.security_scheme =
  {
    scheme_name = Option.value name ~default:(scheme ^ "Auth");
    header_scheme = scheme;
    description =
      Option.value description
        ~default:(Printf.sprintf "Use the complete value: %s <credential>" scheme);
  }

let public =
  {
    security = Api_contract.No_security;
    resolve = (fun _request -> App_effect.return ());
  }

let authenticate_token authenticate encoded_token =
  authenticate encoded_token
  |> App_effect.map (fun principal -> { principal; encoded_token })

let optional ?name ?description ~scheme authenticate =
  let resolve request =
    match request_token ~scheme request with
    | None -> App_effect.return None
    | Some encoded_token ->
        authenticate_token authenticate encoded_token |> App_effect.map Option.some
  in
  {
    security = Api_contract.Optional_token (security_scheme ?name ?description scheme);
    resolve;
  }

let required ?name ?description ~scheme authenticate =
  let resolve request =
    match request_token ~scheme request with
    | None -> App_effect.fail App_error.Missing_token
    | Some encoded_token -> authenticate_token authenticate encoded_token
  in
  {
    security = Api_contract.Required_token (security_scheme ?name ?description scheme);
    resolve;
  }

type 'principal scheme = {
  optional : 'principal authenticated option policy;
  required : 'principal authenticated policy;
}

let scheme ?name ?description ~scheme authenticate =
  {
    optional = optional ?name ?description ~scheme authenticate;
    required = required ?name ?description ~scheme authenticate;
  }

let security policy = policy.security
let resolve policy = policy.resolve
let principal authenticated = authenticated.principal
let encoded_token authenticated = authenticated.encoded_token
