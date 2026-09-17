(** The outbound ports a unit of work can span.

    An application service receives each port it reads through by name, as today, and
    receives a set of these ports from {!Transaction_port.run} when two or more writes
    must share one transaction. The set is the service-facing view of
    {!Postgres_database.transaction}; it names domain ports, never a database handle. *)

type t = {
  accounts : Account_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
  api_keys : Api_key_port.t;
}
