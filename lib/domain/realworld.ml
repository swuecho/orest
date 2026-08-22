type user =
  { id : int64;
    email : string;
    username : string;
    password_hash : string;
    bio : string option;
    image : string option }

type profile =
  { id : int64;
    username : string;
    bio : string option;
    image : string option;
    following : bool }

type article =
  { id : int64;
    slug : string;
    title : string;
    description : string;
    body : string;
    tag_list : string list;
    created_at : Ptime.t;
    updated_at : Ptime.t;
    favorited : bool;
    favorites_count : int64;
    author : profile }

type comment =
  { id : int64;
    article_id : int64;
    author_id : int64;
    body : string;
    created_at : Ptime.t;
    updated_at : Ptime.t;
    author : profile }

type article_filters =
  { tag : string option;
    author : string option;
    favorited_by : string option;
    limit : int32;
    offset : int32 }

type new_article =
  { title : string;
    description : string;
    body : string;
    tag_list : string list }

type article_update =
  { title : string option;
    description : string option;
    body : string option;
    tag_list : string list option }

type user_update =
  { email : string option;
    username : string option;
    password_hash : string option;
    bio : string option option;
    image : string option option }
