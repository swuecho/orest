type t = private
  { create : author_id:int64 -> Realworld_article_validation.create -> (Realworld.article, App_error.t) result Lwt.t;
    get : viewer_id:int64 option -> string -> (Realworld.article, App_error.t) result Lwt.t;
    list : viewer_id:int64 option -> Realworld.article_filters -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    feed : viewer_id:int64 -> limit:int32 -> offset:int32 -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    update : user_id:int64 -> slug:string -> Realworld_article_validation.update -> (Realworld.article, App_error.t) result Lwt.t;
    delete : user_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    favorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t;
    unfavorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t }

val create_service : Realworld_repository.articles -> t
