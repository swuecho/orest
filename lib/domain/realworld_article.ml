type t =
  { id : Article_id.t;
    slug : Slug.t;
    title : string;
    description : string;
    body : string;
    tag_list : string list;
    created_at : Ptime.t;
    updated_at : Ptime.t;
    favorited : bool;
    favorites_count : int64;
    author : Realworld_profile.t }

type filters =
  { tag : string option;
    author : string option;
    favorited_by : string option;
    limit : int32;
    offset : int32 }

type create =
  { title : string;
    description : string;
    body : string;
    tag_list : string list }

type update =
  { title : string option;
    description : string option;
    body : string option;
    tag_list : string list option }
