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

type policies = {
  auth : Account.t Authentication.scheme;
  actor : User_id.t Authentication.policy;
}

type services = {
  accounts : Account_service.t;
  api_keys : Api_key_service.t;
  entries : Entry_service.t;
  workspace : Workspace_controller.services;
}

(* Every controller's endpoints, in the order the server mounts them, each reading its
   policy and its service out of the application's. This one list is both the contract
   and, once bound, the server. *)
let controllers () : (policies, services) Endpoint.deferred list =
  let mount ~auth service endpoints =
    List.map (Endpoint.contramap ~auth service) endpoints
  in
  (* Only the account controller reads the whole principal and its token; every other
     controller acts on behalf of a user and receives just the id. *)
  mount
    ~auth:(fun policies -> policies.auth)
    (fun services -> services.accounts)
    (Account_controller.endpoints ())
  @ mount
      ~auth:(fun policies -> policies.actor)
      (fun services -> services.api_keys)
      (Api_key_controller.endpoints ())
  @ mount
      ~auth:(fun policies -> policies.actor)
      (fun services -> services.entries)
      (Registry_controller.endpoints ())
  @ mount
      ~auth:(fun policies -> policies.actor)
      (fun services -> services.workspace)
      (Workspace_controller.endpoints ())

let specs () = Health.specs () @ List.map Endpoint.spec (controllers ())
let contracts () = Spec.contracts (specs ())

let endpoints ~(runtime : runtime) (ports : ports) =
  let repositories : Repository_set.t =
    {
      accounts = ports.accounts;
      entries = ports.entries;
      workspace = ports.workspace;
      api_keys = ports.api_keys;
    }
  in
  let services : services =
    {
      accounts =
        {
          tokens = runtime.tokens;
          password_hasher = runtime.password_hasher;
          accounts = ports.accounts;
        };
      api_keys = { keys = ports.api_keys; secrets = runtime.api_key_secret };
      entries = { workspace = ports.workspace; repository = ports.entries };
      workspace =
        {
          service = { transaction = ports.transaction; repositories };
          find_user = ports.accounts.by_id;
        };
    }
  in
  let authenticate =
    Authenticator.create ~tokens:runtime.tokens ~accounts:ports.accounts
      ~keys:ports.api_keys ~secrets:runtime.api_key_secret
  in
  let auth = Authentication.bearer authenticate in
  let actor =
    Authentication.map
      (fun authenticated -> (Authentication.principal authenticated : Account.t).id)
      auth.required
  in
  Health.endpoints ~readiness:runtime.readiness
  @ List.map (Endpoint.bind ~auth:{ auth; actor } services) (controllers ())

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
