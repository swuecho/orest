type 'principal authenticate = string -> 'principal App_effect.t
type 'principal authenticated = { principal : 'principal; encoded_token : string }

type 'context policy = {
  security : Api_contract.security;
  resolve : Http.request -> 'context App_effect.t;
}

(* RFC 7235 makes the auth-scheme token case-insensitive and allows more than one space
   before the credentials. More than one wire scheme may be accepted for the same
   credential, which lets a new standard scheme be introduced without breaking clients
   that still send the old one. *)
let request_token ~schemes request =
  match Http.header request "Authorization" with
  | None -> None
  | Some value -> (
      match String.index_opt value ' ' with
      | Some space ->
          let prefix = String.lowercase_ascii (String.sub value 0 space) in
          if
            List.exists
              (fun scheme -> String.equal prefix (String.lowercase_ascii scheme))
              schemes
          then
            let rest = String.sub value (space + 1) (String.length value - space - 1) in
            match String.trim rest with "" -> None | credential -> Some credential
          else None
      | None -> None)

let default_description kind scheme =
  match kind with
  | Api_contract.Http_bearer ->
      "Standard HTTP bearer token in the Authorization header."
  | Api_contract.Header_token ->
      Printf.sprintf "Use the complete value: %s <credential>" scheme
  | Api_contract.Cookie_token cookie -> Printf.sprintf "The %s cookie" cookie

(* A token scheme reads the Authorization header, so documenting it as a cookie would
   make the contract lie; [Security.cookie] is the cookie's documented half. *)
let security_scheme ?name ?description ?(kind = Api_contract.Header_token) scheme :
    Api_contract.security_scheme =
  (match kind with
  | Api_contract.Cookie_token _ ->
      invalid_arg "Authentication.scheme: a cookie is documented by Security.cookie"
  | Api_contract.Header_token | Api_contract.Http_bearer -> ());
  {
    scheme_name = Option.value name ~default:(scheme ^ "Auth");
    scheme_kind = kind;
    header_scheme = scheme;
    description = Option.value description ~default:(default_description kind scheme);
  }

module Security = struct
  type pair = { optional : Api_contract.security; required : Api_contract.security }

  let public = Api_contract.No_security

  let scheme ?name ?description ?kind ~scheme () =
    let documented = security_scheme ?name ?description ?kind scheme in
    {
      optional = Api_contract.Optional_token documented;
      required = Api_contract.Required_token documented;
    }

  let bearer ?name ?description () =
    scheme ?name ?description ~kind:Api_contract.Http_bearer ~scheme:"Bearer" ()

  (* The cookie name lives in the kind; [header_scheme] names an Authorization scheme,
     which a cookie credential does not have. *)
  let cookie ?name ?description ~cookie () =
    let kind = Api_contract.Cookie_token cookie in
    let documented : Api_contract.security_scheme =
      {
        scheme_name = Option.value name ~default:(cookie ^ "Auth");
        scheme_kind = kind;
        header_scheme = "";
        description =
          Option.value description ~default:(default_description kind cookie);
      }
    in
    {
      optional = Api_contract.Optional_token documented;
      required = Api_contract.Required_token documented;
    }
end

let make ~security resolve = { security; resolve }
let public = make ~security:Security.public (fun _request -> App_effect.return ())

let authenticate_token authenticate encoded_token =
  authenticate encoded_token
  |> App_effect.map (fun principal -> { principal; encoded_token })

let accepted ?accept scheme = Option.value accept ~default:[ scheme ]

let optional ?name ?description ?kind ?accept ~scheme authenticate =
  let schemes = accepted ?accept scheme in
  let resolve request =
    match request_token ~schemes request with
    | None -> App_effect.return None
    | Some encoded_token ->
        authenticate_token authenticate encoded_token |> App_effect.map Option.some
  in
  make ~security:(Security.scheme ?name ?description ?kind ~scheme ()).optional resolve

let required ?name ?description ?kind ?accept ~scheme authenticate =
  let schemes = accepted ?accept scheme in
  let resolve request =
    match request_token ~schemes request with
    | None -> App_effect.fail App_error.Missing_token
    | Some encoded_token -> authenticate_token authenticate encoded_token
  in
  make ~security:(Security.scheme ?name ?description ?kind ~scheme ()).required resolve

type 'principal scheme = {
  optional : 'principal authenticated option policy;
  required : 'principal authenticated policy;
}

let scheme ?name ?description ?kind ?accept ~scheme authenticate =
  {
    optional = optional ?name ?description ?kind ?accept ~scheme authenticate;
    required = required ?name ?description ?kind ?accept ~scheme authenticate;
  }

let bearer ?name ?description ?accept authenticate =
  scheme ?name ?description ~kind:Api_contract.Http_bearer ?accept ~scheme:"Bearer"
    authenticate

let cookie ?name ?description ~cookie authenticate =
  let sec = Security.cookie ?name ?description ~cookie () in
  let optional =
    make ~security:sec.optional (fun request ->
        match Http.cookie request cookie with
        | None -> App_effect.return None
        | Some value ->
            authenticate_token authenticate value |> App_effect.map Option.some)
  in
  let required =
    make ~security:sec.required (fun request ->
        match Http.cookie request cookie with
        | None -> App_effect.fail App_error.Missing_token
        | Some value -> authenticate_token authenticate value)
  in
  { optional; required }

let map projection policy =
  {
    policy with
    resolve = (fun request -> App_effect.map projection (policy.resolve request));
  }

let map_effect f policy =
  { policy with resolve = (fun request -> App_effect.bind (policy.resolve request) f) }

let security policy = policy.security
let resolve policy = policy.resolve
let principal authenticated = authenticated.principal
let encoded_token authenticated = authenticated.encoded_token
