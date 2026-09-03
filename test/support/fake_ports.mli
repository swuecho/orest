(** In-memory implementations of every outbound port.

    All fakes created by one [create] call share one store, so projections that cross
    aggregates (an article's author profile, a feed, the tag list) stay consistent, just
    as the PostgreSQL adapters observe one database. Behaviour mirrors the adapters
    where it matters to callers: duplicate slugs fail with [App_error.Conflict "slug"],
    ownership-restricted writes on rows the caller does not own are silently ignored,
    and lists are newest first. *)

val create : unit -> App.ports
