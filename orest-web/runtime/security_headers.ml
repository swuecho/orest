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

let set response name = function
  | Some value -> Dream.set_header response name value
  | None -> ()

let apply headers response =
  set response "Strict-Transport-Security" headers.hsts;
  if headers.content_type_options then
    Dream.set_header response "X-Content-Type-Options" "nosniff";
  set response "Referrer-Policy" headers.referrer_policy;
  set response "X-Frame-Options" headers.frame_options;
  set response "Content-Security-Policy" headers.content_security_policy;
  response

let middleware headers inner request =
  let open Lwt.Syntax in
  let* response = inner request in
  Lwt.return (apply headers response)
