(* Minimal view of a user shared with team and project collaborators: a display name
   and the address a member types to select an owner. It is a domain value and its own
   wire type; see {!Team} for the pattern. *)

type t = {
  id : User_id.t;
  username : Username.t;
  email : Email.t;
  image : string option;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "UserSummary"]

let openapi_schema = t_openapi_schema
