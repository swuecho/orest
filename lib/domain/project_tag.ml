type t = {
  project_id : Project_id.t;
  name : Tag_name.t;
  display_name : string option;
  color : string option;
  protected : bool;
  position : int;
  created_by : User_id.t option;
  created_at : Ptime.t;
}
