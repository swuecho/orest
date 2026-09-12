type t = {
  id : int64;
  project_id : Project_id.t;
  entry_id : Entry_id.t option;
  actor_id : User_id.t option;
  verb : string;
  summary : string;
  metadata : string;
  created_at : Ptime.t;
}
