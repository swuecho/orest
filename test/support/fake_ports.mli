(** In-memory implementations of every outbound port.

    All fakes created by one [create] call share one store, so projections that cross
    aggregates (a project's member summaries, the workspace user directory) stay
    consistent, just as the PostgreSQL adapters observe one database. Behaviour mirrors
    the adapters where it matters to callers: duplicate emails and usernames fail with
    [App_error.Conflict], and lists are newest first. *)

val create : unit -> App.ports

(** Transform one port while retaining the other ports and their shared store. Pass
    these functions to [Harness.create ~configure_ports], or compose them with [|>] when
    building fixtures for a service test. *)

val with_accounts : (Account_port.t -> Account_port.t) -> App.ports -> App.ports
val with_entries : (Entry_port.t -> Entry_port.t) -> App.ports -> App.ports
val with_workspace : (Workspace_port.t -> Workspace_port.t) -> App.ports -> App.ports
val with_api_keys : (Api_key_port.t -> Api_key_port.t) -> App.ports -> App.ports
