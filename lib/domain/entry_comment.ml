type t = {
  id : int64;
  entry_id : Entry_id.t;
  version_number : int option;
  parent_id : int64 option;
  author_id : User_id.t;
  body : string;
  created_at : Ptime.t;
  edited_at : Ptime.t option;
  resolved_at : Ptime.t option;
  resolved_by : User_id.t option;
}
