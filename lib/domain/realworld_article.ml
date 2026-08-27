type t = {
  id : Article_id.t;
  slug : Slug.t;
  title : Article_title.t;
  description : Article_description.t;
  body : Article_body.t;
  tag_list : Article_tag.t list;
  created_at : Ptime.t;
  updated_at : Ptime.t;
  favorited : bool;
  favorites_count : int64;
  author : Realworld_profile.t;
}

type filters = {
  tag : string option;
  author : string option;
  favorited_by : string option;
  limit : int32;
  offset : int32;
}

type create = {
  title : Article_title.t;
  description : Article_description.t;
  body : Article_body.t;
  tag_list : Article_tag.t list;
}

type update = {
  title : Article_title.t option;
  description : Article_description.t option;
  body : Article_body.t option;
  tag_list : Article_tag.t list option;
}

(** [can_be_modified_by user_id article] is the domain ownership rule shared by
    article update and deletion use cases. *)
let can_be_modified_by user_id (article : t) =
  User_id.equal article.author.id user_id
