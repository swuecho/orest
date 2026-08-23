type t =
  { users : Realworld_user_service.t;
    profiles : Realworld_profile_service.t;
    articles : Realworld_article_service.t;
    comments : Realworld_comment_service.t;
    tags : Realworld_tag_service.t }

let create ~secret ~(users : Realworld_user_port.t)
    ~(profiles : Realworld_profile_port.t)
    ~(articles : Realworld_article_port.t)
    ~(comments : Realworld_comment_port.t) ~(tags : Realworld_tag_port.t) =
  { users =
      Realworld_user_service.create ~secret ~users ~profiles;
    profiles = Realworld_profile_service.create profiles;
    articles = Realworld_article_service.create_service articles;
    comments =
      Realworld_comment_service.create_service ~articles ~comments;
    tags = Realworld_tag_service.create tags }
