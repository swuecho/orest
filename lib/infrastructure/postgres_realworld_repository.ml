type pool = Postgres_realworld_support.pool

let create pool : Realworld_repository.t =
  { users = Postgres_realworld_user_repository.create pool;
    profiles = Postgres_realworld_profile_repository.create pool;
    articles = Postgres_realworld_article_repository.create pool;
    comments = Postgres_realworld_comment_repository.create pool;
    tags = Postgres_realworld_tag_repository.create pool }
