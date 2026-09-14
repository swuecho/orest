type ports = {
  accounts : Account_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
}

type runtime = {
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  readiness : unit -> unit App_effect.t;
}

let endpoints ~runtime ports =
  let accounts =
    Account_service.create ~tokens:runtime.tokens
      ~password_hasher:runtime.password_hasher ~accounts:ports.accounts
  in
  let entries = Entry_service.create ~workspace:ports.workspace ports.entries in
  let workspace = Workspace_service.create ports.workspace in
  let auth = Authentication.bearer accounts.authenticate in
  Health.endpoints ~readiness:runtime.readiness
  @ Account_controller.endpoints ~auth accounts
  @ Registry_controller.endpoints ~auth entries
  @ Workspace_controller.endpoints ~auth ~find_user:ports.accounts.by_id workspace

let api_title = "Orest registry API"

let handler ?logger ~(config : Config.t) ~shutdown ~runtime ports =
  Server.handler ?logger ~title:api_title
    ~servers:[ Config.Public_url.to_string config.public_api_url ]
    config.server ~shutdown (endpoints ~runtime ports)
