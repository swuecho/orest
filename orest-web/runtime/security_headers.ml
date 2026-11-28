(* Response security headers, applied to every response by {!Server.handler}. Defaults
   are safe for a JSON API and for the documentation page: they do not restrict scripts,
   so the docs render, but they forbid framing and MIME sniffing. An application that
   wants a strict API-only policy overrides the CSP. HSTS is sent on every response; a
   browser only honors it over HTTPS. *)

type t = {
  hsts : string option;
  content_type_options : bool;
  referrer_policy : string option;
  frame_options : string option;
  content_security_policy : string option;
}

let default =
  {
    hsts = Some "max-age=31536000; includeSubDomains";
    content_type_options = true;
    referrer_policy = Some "strict-origin-when-cross-origin";
    frame_options = Some "DENY";
    content_security_policy = Some "frame-ancestors 'none'";
  }

let none =
  {
    hsts = None;
    content_type_options = false;
    referrer_policy = None;
    frame_options = None;
    content_security_policy = None;
  }

let set name value response =
  match value with
  | Some value -> Http.set_header response name value
  | None -> response

let apply headers response =
  response
  |> set "Strict-Transport-Security" headers.hsts
  |> (fun r ->
  if headers.content_type_options then
    Http.set_header r "X-Content-Type-Options" "nosniff"
  else r)
  |> set "Referrer-Policy" headers.referrer_policy
  |> set "X-Frame-Options" headers.frame_options
  |> set "Content-Security-Policy" headers.content_security_policy

let middleware headers inner request =
  let open Lwt.Syntax in
  let+ response = inner request in
  apply headers response
