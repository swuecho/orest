type ports = {
  todos : Todo_repository.t;
  users : Realworld_user_port.t;
  profiles : Realworld_profile_port.t;
  articles : Realworld_article_port.t;
  comments : Realworld_comment_port.t;
  tags : Realworld_tag_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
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
  let entries = Entry_service.create ~workspace:ports.workspace ports.entries in
  let workspace = Workspace_service.create ports.workspace in
  let auth = Authentication.bearer ~accept:[ "Bearer"; "Token" ] users.authenticate in
  Health.endpoints ~readiness:runtime.readiness
  @ Todo_controller.endpoints
      ~service:(Todo_service.create ports.todos)
      ~public_todos_url:(Config.Public_url.to_string config.public_todos_url)
  @ Realworld_controller.endpoints ~users ~profiles ~articles ~comments ~tags
  @ Registry_controller.endpoints ~auth entries
  @ Workspace_controller.endpoints ~auth ~find_user:ports.users.by_id workspace

let api_title = "OCaml Todo and RealWorld APIs"

let handler ?logger ~(config : Config.t) ~shutdown ~runtime ports =
  Server.handler ?logger ~title:api_title
    ~servers:[ Config.Public_url.to_string config.public_api_url ]
    config.server ~shutdown (endpoints ~config ~runtime ports)
