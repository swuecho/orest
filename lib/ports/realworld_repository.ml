type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type users =
  { create : email:Email.t -> username:Username.t -> password_hash:Password_hash.t -> Realworld.user result_lwt;
    by_email : Email.t -> Realworld.login_record option result_lwt;
    by_id : User_id.t -> Realworld.user option result_lwt;
    update : User_id.t -> Realworld.user_update -> Realworld.user option result_lwt }

type profiles =
  { get : viewer_id:User_id.t option -> Username.t -> Realworld.profile option result_lwt;
    follow : follower_id:User_id.t -> Username.t -> unit result_lwt;
    unfollow : follower_id:User_id.t -> Username.t -> unit result_lwt }

type articles =
  { create : author_id:User_id.t -> slug:Slug.t -> Realworld.new_article -> Article_id.t result_lwt;
    get : viewer_id:User_id.t option -> Slug.t -> Realworld.article option result_lwt;
    list : viewer_id:User_id.t option -> Realworld.article_filters -> (Realworld.article list * int64) result_lwt;
    feed : viewer_id:User_id.t -> limit:int32 -> offset:int32 -> (Realworld.article list * int64) result_lwt;
    update : author_id:User_id.t -> slug:Slug.t -> new_slug:Slug.t option -> Realworld.article_update -> Slug.t option result_lwt;
    delete : author_id:User_id.t -> slug:Slug.t -> unit result_lwt;
    favorite : user_id:User_id.t -> slug:Slug.t -> unit result_lwt;
    unfavorite : user_id:User_id.t -> slug:Slug.t -> unit result_lwt }

type comments =
  { create : author_id:User_id.t -> slug:Slug.t -> body:string -> Comment_id.t result_lwt;
    get : viewer_id:User_id.t option -> Comment_id.t -> Realworld.comment option result_lwt;
    list : viewer_id:User_id.t option -> slug:Slug.t -> Realworld.comment list result_lwt;
    delete : author_id:User_id.t -> id:Comment_id.t -> unit result_lwt }

type tags = { list : unit -> string list result_lwt }

type t =
  { users : users;
    profiles : profiles;
    articles : articles;
    comments : comments;
    tags : tags }
