type t = private
  { create : user_id:int64 -> slug:string -> Realworld_comment_validation.create -> (Realworld.comment, App_error.t) result Lwt.t;
    list : viewer_id:int64 option -> slug:string -> (Realworld.comment list, App_error.t) result Lwt.t;
    delete : user_id:int64 -> slug:string -> id:int64 -> (unit, App_error.t) result Lwt.t }

val create_service :
  articles:Realworld_repository.articles -> comments:Realworld_repository.comments -> t
