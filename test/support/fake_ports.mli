(** In-memory implementations of every outbound port.

    All fakes created by one [create] call share one store, so projections that cross
    aggregates (an article's author profile, a feed, the tag list) stay consistent, just
    as the PostgreSQL adapters observe one database. Behaviour mirrors the adapters
    where it matters to callers: duplicate slugs fail with [App_error.Conflict "slug"],
    ownership-restricted writes on rows the caller does not own are silently ignored,
    and lists are newest first. *)

val create : unit -> App.ports

(** Transform one port while retaining the other ports and their shared store. Pass
    these functions to [Harness.create ~configure_ports], or compose them with [|>] when
    building fixtures for a service test. *)

val with_todos : (Todo_repository.t -> Todo_repository.t) -> App.ports -> App.ports

val with_users :
  (Realworld_user_port.t -> Realworld_user_port.t) -> App.ports -> App.ports

val with_profiles :
  (Realworld_profile_port.t -> Realworld_profile_port.t) -> App.ports -> App.ports

val with_articles :
  (Realworld_article_port.t -> Realworld_article_port.t) -> App.ports -> App.ports

val with_comments :
  (Realworld_comment_port.t -> Realworld_comment_port.t) -> App.ports -> App.ports

val with_tags : (Realworld_tag_port.t -> Realworld_tag_port.t) -> App.ports -> App.ports
val with_entries : (Entry_port.t -> Entry_port.t) -> App.ports -> App.ports
