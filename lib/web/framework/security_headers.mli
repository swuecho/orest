(** Response security headers.

    {!Server.handler} applies these to every response, including errors, timeouts, and
    router fallbacks. The {!default} set adds HSTS, [X-Content-Type-Options: nosniff], a
    referrer policy, [X-Frame-Options: DENY], and a CSP that only forbids framing, so
    the OpenAPI documentation page still renders. {!none} disables them. *)

type t = {
  hsts : string option;  (** [Strict-Transport-Security], when set. *)
  content_type_options : bool;
      (** Whether to send [X-Content-Type-Options: nosniff]. *)
  referrer_policy : string option;
  frame_options : string option;
  content_security_policy : string option;
}

val default : t
(** The recommended policy; see the module description. *)

val none : t
(** No security headers; for a deployment that sets them at the edge. *)

val apply : t -> Dream.response -> Dream.response
val middleware : t -> Dream.middleware
