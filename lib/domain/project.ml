(* A project is a domain value and its own wire type; see {!Team} for the pattern. *)

type t = {
  id : Project_id.t;
  team_id : Team_id.t; [@key "teamId"]
  slug : Project_slug.t;
  name : string;
  description : string option;
  created_by : User_id.t; [@key "createdBy"]
  created_at : Timestamp.t; [@key "createdAt"]
  archived_at : Timestamp.t option; [@key "archivedAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Project"]

let openapi_schema = t_openapi_schema
