(* A project is a domain value and its own wire type; see {!Team} for the pattern. *)

type t = {
  id : Project_id.t;
  team_id : Team_id.t;
  slug : Project_slug.t;
  name : string;
  description : string option;
  created_by : User_id.t;
  created_at : Timestamp.t;
  archived_at : Timestamp.t option;
}
[@@deriving yojson, openapi_schema]
[@@openapi.component "Project"]
[@@openapi.rename_all "camelCase"]
