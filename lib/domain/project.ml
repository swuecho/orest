type t = {
  id : Project_id.t;
  team_id : Team_id.t;
  slug : Project_slug.t;
  name : string;
  description : string option;
  created_by : User_id.t;
  created_at : Ptime.t;
  archived_at : Ptime.t option;
}
