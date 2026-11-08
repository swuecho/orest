type ports = {
  accounts : Account_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
  api_keys : Api_key_port.t;
  transaction : Transaction_port.t;
}

type runtime = {
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  api_key_secret : Api_key_secret.t;
  readiness : unit -> unit App_effect.t;
}

let endpoints ~runtime ports =
  let repositories : Repository_set.t =
    {
      accounts = ports.accounts;
      entries = ports.entries;
      workspace = ports.workspace;
      api_keys = ports.api_keys;
    }
  in
  let accounts : Account_service.t =
    {
      tokens = runtime.tokens;
      password_hasher = runtime.password_hasher;
      accounts = ports.accounts;
    }
  in
  let entries : Entry_service.t =
    { workspace = ports.workspace; repository = ports.entries }
  in
  let workspace : Workspace_service.t =
    { transaction = ports.transaction; repositories }
  in
  let api_keys : Api_key_service.t =
    { keys = ports.api_keys; secrets = runtime.api_key_secret }
  in
  let authenticate =
    Authenticator.create ~tokens:runtime.tokens ~accounts:ports.accounts
      ~keys:ports.api_keys ~secrets:runtime.api_key_secret
  in
  let auth = Authentication.bearer authenticate in
  (* Only the account controller reads the whole principal and its token; every other
     controller acts on behalf of a user and receives just the id, projected once
     here. *)
  let actor =
    Authentication.map
      (fun authenticated -> (Authentication.principal authenticated : Account.t).id)
      auth.required
  in
  Health.endpoints ~readiness:runtime.readiness
  @ Account_controller.endpoints ~auth accounts
  @ Api_key_controller.endpoints ~auth:actor api_keys
  @ Registry_controller.endpoints ~auth:actor entries
  @ Workspace_controller.endpoints ~auth:actor ~find_user:ports.accounts.by_id workspace

let contracts () = Spec.contracts (Health.specs () @ Api_specs.all ())
let api_title = "Orest registry API"

(* Login and registration hash the password with Argon2id, which is deliberately
   expensive; limiting those two paths by client address protects the process from
   repeated hashing as well as from credential guessing. *)
let credential_paths = [ "/api/users"; "/api/users/login" ]

let request_path request =
  let target = Dream.target request in
  match String.index_opt target '?' with
  | Some index -> String.sub target 0 index
  | None -> target

let auth_rate_limit ~trusted_proxies limiter =
  Rate_limit.middleware
    ~key:(fun request ->
      match Dream.method_ request with
      | `POST when List.mem (request_path request) credential_paths ->
          Some ("auth:" ^ Rate_limit.client_address ~trusted_proxies request)
      | _ -> None)
    limiter

let handler ?logger ~(config : Config.t) ~shutdown ~runtime ports =
  Server.handler ?logger ~title:api_title
    ~servers:[ Config.Public_url.to_string config.public_api_url ]
    config.server ~shutdown (endpoints ~runtime ports)
