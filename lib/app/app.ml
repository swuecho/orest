type ports = {
  todos : Todo_repository.t;
  users : Realworld_user_port.t;
  profiles : Realworld_profile_port.t;
  articles : Realworld_article_port.t;
  comments : Realworld_comment_port.t;
  tags : Realworld_tag_port.t;
}

type runtime = {
  randomness : Runtime.Randomness.t;
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  readiness : unit -> unit App_effect.t;
}

let endpoints ~(config : Config.t) ~runtime ports =
  let users =
    Realworld_user_service.create ~tokens:runtime.tokens
      ~password_hasher:runtime.password_hasher ~users:ports.users
      ~profiles:ports.profiles
  in
  let profiles = Realworld_profile_service.create ports.profiles in
  let articles =
    Realworld_article_service.create ~randomness:runtime.randomness ports.articles
  in
  let comments =
    Realworld_comment_service.create ~find_article:ports.articles.get
      ~comments:ports.comments
  in
  let tags = Realworld_tag_service.create ports.tags in
  Health_controller.endpoints ~readiness:runtime.readiness
  @ Todo_controller.endpoints
      ~service:(Todo_service.create ports.todos)
      ~public_todos_url:(Config.Public_url.to_string config.public_todos_url)
  @ Realworld_controller.endpoints ~users ~profiles ~articles ~comments ~tags

let options _request = Dream.empty `No_Content

let handler ?(logger = true) ~(config : Config.t) ~shutdown ~runtime ports =
  let endpoints = endpoints ~config ~runtime ports in
  let log = if logger then Dream.logger else Fun.id in
  Server_shutdown.middleware shutdown
  @@ Http.correlate @@ log
  @@ Middleware.cors ~allow_origin:config.cors_allow_origin
  @@ Http.limit_json_body ~max_bytes:config.max_json_body_bytes
  @@ Dream.router
       ((Dream.options "/**" options :: Api_docs.routes endpoints)
       @ Endpoint.dream_routes endpoints)
