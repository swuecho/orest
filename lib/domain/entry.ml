type t = {
  id : Entry_id.t;
  project_id : Project_id.t;
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  visibility : Entry_visibility.t;
  status : Entry_status.t;
  archived_at : Ptime.t option;
  created_by : User_id.t;
  created_at : Ptime.t;
  updated_at : Ptime.t;
}
