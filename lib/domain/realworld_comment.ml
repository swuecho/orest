type t = {
  id : Comment_id.t;
  article_id : Article_id.t;
  author_id : User_id.t;
  body : Comment_body.t;
  created_at : Ptime.t;
  updated_at : Ptime.t;
  author : Realworld_profile.t;
}
