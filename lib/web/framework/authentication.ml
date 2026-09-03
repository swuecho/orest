type 'principal authenticate = string -> 'principal App_effect.t
type 'principal authenticated = { principal : 'principal; encoded_token : string }

type 'context policy = {
  security : Api_contract.security;
  resolve : Dream.request -> 'context App_effect.t;
}

let request_token ~scheme request =
  let prefix = scheme ^ " " in
  let prefix_length = String.length prefix in
  match Dream.header request "Authorization" with
  | Some value
    when String.length value > prefix_length
         && String.sub value 0 prefix_length = prefix ->
      Some (String.sub value prefix_length (String.length value - prefix_length))
  | _ -> None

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
