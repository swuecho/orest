(** The application-level transaction boundary.

    A service runs a unit of work through {!run} and receives ports backed by one
    database transaction: either every write commits or every write rolls back. The
    service names no database, driver, or connection; {!Postgres_database.transaction}
    implements the guarantee in {!Postgres_transaction}.

    Open the scope in the use case, around the writes that belong together. Reads that
    authorize the writes belong outside it. Do not call a port operation that already
    owns a transaction (such as workspace default-project provisioning) inside the
    callback; the adapter rejects nested scopes. *)

type t = {
  run :
    'a.
    operation:string ->
    Repository_set.t ->
    (Repository_set.t -> 'a App_effect.t) ->
    'a App_effect.t;
}
(** [run ~operation repositories f] scopes [repositories] to one transaction and passes
    the scoped replacements to [f]. [operation] labels the transaction for diagnostics.
    A business, decoding, or infrastructure failure rolls back; success commits.
    Exceptions and cancellation also roll back.

    The caller passes the ports it holds so that an adapter which cannot reuse them (a
    pool-backed repository cannot move to the transaction's connection) can rebuild
    them, and so a test double can keep the caller's overrides. *)
