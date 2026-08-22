type 'a result_lwt = ('a, App_error.t) result Lwt.t

type users =
  { create : email:string -> username:string -> password_hash:string -> Realworld.user result_lwt;
    by_email : string -> Realworld.user option result_lwt;
    by_id : int64 -> Realworld.user option result_lwt;
    update : int64 -> Realworld.user_update -> Realworld.user option result_lwt }

type profiles =
  { get : viewer_id:int64 option -> string -> Realworld.profile option result_lwt;
    follow : follower_id:int64 -> string -> unit result_lwt;
    unfollow : follower_id:int64 -> string -> unit result_lwt }

type articles =
  { create : author_id:int64 -> slug:string -> Realworld.new_article -> int64 result_lwt;
    get : viewer_id:int64 option -> string -> Realworld.article option result_lwt;
    list : viewer_id:int64 option -> Realworld.article_filters -> (Realworld.article list * int64) result_lwt;
    feed : viewer_id:int64 -> limit:int32 -> offset:int32 -> (Realworld.article list * int64) result_lwt;
    update : author_id:int64 -> slug:string -> new_slug:string option -> Realworld.article_update -> string option result_lwt;
    delete : author_id:int64 -> slug:string -> unit result_lwt;
    favorite : user_id:int64 -> slug:string -> unit result_lwt;
    unfavorite : user_id:int64 -> slug:string -> unit result_lwt }

type comments =
  { create : author_id:int64 -> slug:string -> body:string -> int64 result_lwt;
    get : viewer_id:int64 option -> int64 -> Realworld.comment option result_lwt;
    list : viewer_id:int64 option -> slug:string -> Realworld.comment list result_lwt;
    delete : author_id:int64 -> id:int64 -> unit result_lwt }

type tags = { list : unit -> string list result_lwt }

type t =
  { users : users;
    profiles : profiles;
    articles : articles;
    comments : comments;
    tags : tags }
