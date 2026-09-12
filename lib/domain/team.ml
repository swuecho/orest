type t = {
  id : Team_id.t;
  slug : Team_slug.t;
  name : string;
  is_personal : bool;
  created_by : User_id.t;
  created_at : Ptime.t;
}
