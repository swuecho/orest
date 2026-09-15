(* Minimal, non-sensitive view of a user used for display in the UI. It is a domain
   value and its own wire type; see {!Team} for the pattern. *)

type t = { id : User_id.t; username : Username.t; image : string option }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "UserSummary"]

let openapi_schema = t_openapi_schema
