type t = {
  id : Entry_id.t;
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  created_by : User_id.t;
  created_at : Ptime.t;
  updated_at : Ptime.t;
}
