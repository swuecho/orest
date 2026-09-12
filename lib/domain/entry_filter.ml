type t = {
  project_id : Project_id.t;
  kind : Entry_kind.t option;
  tag : Tag_name.t option;
  status : Entry_status.t option;
  starred_by : User_id.t option;
  query : string option;
  pagination : Pagination.t;
}
