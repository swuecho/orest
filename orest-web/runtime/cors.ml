type t = {
  allow_methods : string list;
  allow_headers : string list;
  expose_headers : string list;
  allow_credentials : bool;
  max_age_seconds : int;
}

let default =
  {
    allow_methods = [ "GET"; "HEAD"; "POST"; "PUT"; "PATCH"; "DELETE"; "OPTIONS" ];
    allow_headers =
      [ "Accept"; "Authorization"; "Content-Type"; "Idempotency-Key"; "X-Request-Id" ];
    expose_headers = [ "Idempotent-Replayed"; "X-Request-Id"; "X-Trace-Id" ];
    allow_credentials = true;
    max_age_seconds = 86400;
  }

let split_origins value =
  value |> String.split_on_char ',' |> List.map String.trim
  |> List.filter (fun origin -> not (String.equal origin ""))

(* A response that depends on the origin must say so, or a shared cache may serve one
   origin's answer to another. A configured allow-list echoes the request's [Origin]
   only when it matches, omitting [Access-Control-Allow-Origin] otherwise while keeping
   [Vary: Origin]. The wildcard form never carries credentials. *)
let middleware ~allow_origin ~(cors : t) inner request =
  let open Lwt.Syntax in
  let+ response = inner request in
  let allowed = split_origins allow_origin in
  let wildcard = List.mem "*" allowed in
  let selected =
    if wildcard then Some "*"
    else
      match Http.header request "Origin" with
      | Some origin when List.mem origin allowed -> Some origin
      | _ -> None
  in
  let vary = if wildcard then [] else [ ("Vary", "Origin") ] in
  let headers =
    match selected with
    | None -> vary
    | Some selected -> (
        let credentials = cors.allow_credentials && not wildcard in
        [
          ("Access-Control-Allow-Origin", selected);
          ("Access-Control-Allow-Headers", String.concat ", " cors.allow_headers);
          ("Access-Control-Allow-Methods", String.concat ", " cors.allow_methods);
          ("Access-Control-Expose-Headers", String.concat ", " cors.expose_headers);
        ]
        @ (if credentials then [ ("Access-Control-Allow-Credentials", "true") ] else [])
        @ vary
        @
        match Http.meth request with
        | `OPTIONS -> [ ("Access-Control-Max-Age", string_of_int cors.max_age_seconds) ]
        | _ -> [])
  in
  List.fold_left
    (fun response (name, value) -> Http.add_header response name value)
    response headers

let preflight _request = Lwt.return (Http.empty `No_Content)
