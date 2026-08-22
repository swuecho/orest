type t =
  { create_user :
      email:string -> username:string -> password_hash:string ->
      (Realworld.user, App_error.t) result Lwt.t;
    user_by_email : string -> (Realworld.user option, App_error.t) result Lwt.t;
    user_by_id : int64 -> (Realworld.user option, App_error.t) result Lwt.t;
    update_user : int64 -> Realworld.user_update -> (Realworld.user option, App_error.t) result Lwt.t;
    profile : viewer_id:int64 option -> string -> (Realworld.profile option, App_error.t) result Lwt.t;
    follow : follower_id:int64 -> string -> (unit, App_error.t) result Lwt.t;
    unfollow : follower_id:int64 -> string -> (unit, App_error.t) result Lwt.t;
    create_article : author_id:int64 -> slug:string -> Realworld.new_article -> (int64, App_error.t) result Lwt.t;
    article : viewer_id:int64 option -> string -> (Realworld.article option, App_error.t) result Lwt.t;
    list_articles : viewer_id:int64 option -> Realworld.article_filters -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    feed : viewer_id:int64 -> limit:int32 -> offset:int32 -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    update_article : author_id:int64 -> slug:string -> new_slug:string option -> Realworld.article_update -> (string option, App_error.t) result Lwt.t;
    replace_tags : article_id:int64 -> string list -> (unit, App_error.t) result Lwt.t;
    delete_article : author_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    favorite : user_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    unfavorite : user_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    create_comment : author_id:int64 -> slug:string -> body:string -> (int64, App_error.t) result Lwt.t;
    comment : viewer_id:int64 option -> int64 -> (Realworld.comment option, App_error.t) result Lwt.t;
    comments : viewer_id:int64 option -> slug:string -> (Realworld.comment list, App_error.t) result Lwt.t;
    delete_comment : author_id:int64 -> id:int64 -> (unit, App_error.t) result Lwt.t;
    tags : unit -> (string list, App_error.t) result Lwt.t }
