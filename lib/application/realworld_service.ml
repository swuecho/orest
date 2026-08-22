type t =
  { users : Realworld_user_service.t;
    profiles : Realworld_profile_service.t;
    articles : Realworld_article_service.t;
    comments : Realworld_comment_service.t;
    tags : Realworld_tag_service.t }

let create ~secret (repositories : Realworld_repository.t) =
  { users =
      Realworld_user_service.create ~secret ~users:repositories.users
        ~profiles:repositories.profiles;
    profiles = Realworld_profile_service.create repositories.profiles;
    articles = Realworld_article_service.create_service repositories.articles;
    comments =
      Realworld_comment_service.create_service ~articles:repositories.articles
        ~comments:repositories.comments;
    tags = Realworld_tag_service.create repositories.tags }
