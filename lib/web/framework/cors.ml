type t = {
  allow_methods : string list;
  allow_headers : string list;
  expose_headers : string list;
  allow_credentials : bool;
  max_age_seconds : int;
}

let default_allow_methods =
  [ "GET"; "HEAD"; "POST"; "PUT"; "PATCH"; "DELETE"; "OPTIONS" ]

let default_allow_headers =
  [ "Accept"; "Authorization"; "Content-Type"; "X-Request-Id" ]

let default_expose_headers = [ "X-Request-Id"; "X-Trace-Id" ]
let default_allow_credentials = true
let default_max_age_seconds = 86400

let default =
  {
    allow_methods = default_allow_methods;
    allow_headers = default_allow_headers;
    expose_headers = default_expose_headers;
    allow_credentials = default_allow_credentials;
    max_age_seconds = default_max_age_seconds;
  }

let make ?(allow_methods = default_allow_methods)
    ?(allow_headers = default_allow_headers) ?(expose_headers = default_expose_headers)
    ?(allow_credentials = default_allow_credentials)
    ?(max_age_seconds = default_max_age_seconds) () =
  { allow_methods; allow_headers; expose_headers; allow_credentials; max_age_seconds }

let split_origins value =
  value |> String.split_on_char ',' |> List.map String.trim
  |> List.filter (fun origin -> not (String.equal origin ""))

(* A response that depends on the origin must say so, or a shared cache may serve one
   origin's answer to another. A configured allow-list is echoed back per request so an
   allowed origin can carry credentials and read the correlation header; the wildcard
   form can do neither, so credentials are dropped to keep the response valid. *)
let middleware ~allow_origin ~(cors : t) inner request =
  let open Lwt.Syntax in
  let* response = inner request in
  let allowed = split_origins allow_origin in
  let wildcard = List.mem "*" allowed in
  let selected =
    if wildcard then "*"
    else
      match Dream.header request "Origin" with
      | Some origin when List.mem origin allowed -> origin
      | _ -> ( match allowed with origin :: _ -> origin | [] -> allow_origin)
  in
  let credentials = cors.allow_credentials && not wildcard in
  let headers =
    [
      ("Access-Control-Allow-Origin", selected);
      ("Access-Control-Allow-Headers", String.concat ", " cors.allow_headers);
      ("Access-Control-Allow-Methods", String.concat ", " cors.allow_methods);
      ("Access-Control-Expose-Headers", String.concat ", " cors.expose_headers);
    ]
    @ (if credentials then [ ("Access-Control-Allow-Credentials", "true") ] else [])
    @ (if wildcard then [] else [ ("Vary", "Origin") ])
    @
    match Dream.method_ request with
    | `OPTIONS -> [ ("Access-Control-Max-Age", string_of_int cors.max_age_seconds) ]
    | _ -> []
  in
  List.iter (fun (name, value) -> Dream.add_header response name value) headers;
  Lwt.return response

let preflight _request = Dream.empty `No_Content
