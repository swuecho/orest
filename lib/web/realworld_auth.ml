type authenticate = string -> Realworld.user App_effect.t
type authenticated = { user : Realworld.user; encoded_token : string }

type 'context policy = {
  security : Api_contract.security;
  resolve : Dream.request -> 'context App_effect.t;
}

let request_token request =
  match Dream.header request "Authorization" with
  | Some value when String.length value > 6 && String.sub value 0 6 = "Token " ->
      Some (String.sub value 6 (String.length value - 6))
  | _ -> None

let public =
  {
    security = Api_contract.No_security;
    resolve = (fun _request -> App_effect.return ());
  }

let authenticate_token authenticate encoded_token =
  authenticate encoded_token |> App_effect.map (fun user -> { user; encoded_token })

let optional authenticate =
  let resolve request =
    match request_token request with
    | None -> App_effect.return None
    | Some encoded_token ->
        authenticate_token authenticate encoded_token |> App_effect.map Option.some
  in
  { security = Api_contract.Optional_token; resolve }

let required authenticate =
  let resolve request =
    match request_token request with
    | None -> App_effect.fail App_error.Missing_token
    | Some encoded_token -> authenticate_token authenticate encoded_token
  in
  { security = Api_contract.Required_token; resolve }

let security policy = policy.security
let resolve policy = policy.resolve
let user authenticated = authenticated.user
let user_id authenticated = authenticated.user.id
let encoded_token authenticated = authenticated.encoded_token
let optional_user_id authenticated = Option.map user_id authenticated
