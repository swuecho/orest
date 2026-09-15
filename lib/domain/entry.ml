(* A registry entry is a domain value and its own wire type; see {!Team} for the
   pattern. The identifier and enum value types carry their own wire codecs. *)

type t = {
  id : Entry_id.t;
  project_id : Project_id.t; [@key "projectId"]
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  visibility : Entry_visibility.t;
  status : Entry_status.t;
  archived_at : Timestamp.t option; [@key "archivedAt"]
  created_by : User_id.t; [@key "createdBy"]
  created_at : Timestamp.t; [@key "createdAt"]
  updated_at : Timestamp.t; [@key "updatedAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "RegistryEntry"]

let openapi_schema = t_openapi_schema
