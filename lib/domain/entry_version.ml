type t = {
  id : int64;
  entry_id : Entry_id.t;
  number : int;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  author_id : User_id.t;
  created_at : Ptime.t;
}
