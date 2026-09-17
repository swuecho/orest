(* The PostgreSQL implementation of {!Transaction_port}. It rebuilds every repository on
   the scoped database so each repository's ordinary execution helpers share one
   connection and one transaction. *)

let repositories (database : Database.t) : Repository_set.t =
  {
    Repository_set.accounts = Postgres_account_repository.create database;
    entries = Postgres_entry_repository.create database;
    workspace = Postgres_workspace_repository.create database;
    api_keys = Postgres_api_key_repository.create database;
  }

let create (database : Database.t) : Transaction_port.t =
  let run :
      'a.
      operation:string ->
      Repository_set.t ->
      (Repository_set.t -> 'a App_effect.t) ->
      'a App_effect.t =
   fun ~operation _pooled f ->
    Database.transaction ~operation database (fun scoped -> f (repositories scoped))
  in
  { Transaction_port.run }
