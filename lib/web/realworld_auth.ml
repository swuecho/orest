type authenticate = string -> (Realworld.user, App_error.t) result Lwt.t
type authenticated = { user : Realworld.user; encoded_token : string }

type 'context policy = {
  security : Api_contract.security;
  resolve : Dream.request -> ('context, App_error.t) result Lwt.t;
}

let request_token request =
  match Dream.header request "Authorization" with
  | Some value when String.length value > 6 && String.sub value 0 6 = "Token " ->
      Some (String.sub value 6 (String.length value - 6))
  | _ -> None

let public =
  {
    security = Api_contract.No_security;
    resolve = (fun _request -> Lwt_result.return ());
  }

let authenticate_token authenticate encoded_token =
  authenticate encoded_token |> Lwt_result.map (fun user -> { user; encoded_token })

let optional authenticate =
  let resolve request =
    match request_token request with
    | None -> Lwt_result.return None
    | Some encoded_token ->
        authenticate_token authenticate encoded_token |> Lwt_result.map Option.some
  in
  { security = Api_contract.Optional_token; resolve }

let required authenticate =
  let resolve request =
    match request_token request with
    | None -> Lwt_result.fail App_error.Missing_token
    | Some encoded_token -> authenticate_token authenticate encoded_token
  in
  { security = Api_contract.Required_token; resolve }

let security policy = policy.security
let resolve policy = policy.resolve
let user authenticated = authenticated.user
let user_id authenticated = authenticated.user.id
let encoded_token authenticated = authenticated.encoded_token
let optional_user_id authenticated = Option.map user_id authenticated
