type t = {
  id : Article_id.t;
  slug : Slug.t;
  title : Article_title.t;
  description : Article_description.t;
  body : Article_body.t;
  tag_list : Article_tag.t list;
  created_at : Ptime.t;
  updated_at : Ptime.t;
  favorites_count : int64;
  author_id : User_id.t;
}

type filters = {
  tag : Article_tag.t option;
  author : Username.t option;
  favorited_by : Username.t option;
  pagination : Pagination.t;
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

(** [can_be_modified_by user_id article] is the domain ownership rule shared by article
    update and deletion use cases. *)
let can_be_modified_by user_id (article : t) = User_id.equal article.author_id user_id
