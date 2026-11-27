(** An {!Orest_web.Idempotency.store} in PostgreSQL, shared by every instance of a
    server.

    Keys live in one table; create it with a migration holding {!create_table_sql}.
    Claiming a key is one [INSERT ... ON CONFLICT DO NOTHING], so two instances that
    receive the same retry at once cannot both run it. A key older than [ttl] seconds is
    deleted when it is next used.

    {[
    Server.run ~idempotency:(Idempotency_store.create database) ...
    ]} *)

val create_table_sql : string
(** The table the store uses, [orest_idempotency_keys], for a migration. *)

val create : ?ttl:float -> Database.t -> Orest_web.Idempotency.store
(** [ttl] defaults to 24 hours. A database failure fails the request it belongs to,
    which the endpoint's error policy answers as a [500]. *)
