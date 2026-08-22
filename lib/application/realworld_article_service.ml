open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { create : author_id:int64 -> Realworld_article_validation.create -> (Realworld.article, App_error.t) result Lwt.t;
    get : viewer_id:int64 option -> string -> (Realworld.article, App_error.t) result Lwt.t;
    list : viewer_id:int64 option -> Realworld.article_filters -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    feed : viewer_id:int64 -> limit:int32 -> offset:int32 -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    update : user_id:int64 -> slug:string -> Realworld_article_validation.update -> (Realworld.article, App_error.t) result Lwt.t;
    delete : user_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    favorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t;
    unfavorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t }

let create_service (repository : Realworld_repository.articles) =
  let get ~viewer_id slug =
    let* found = repository.get ~viewer_id slug in
    Lwt.return (Result.bind found (Support.require "article"))
  in
  let create ~author_id (Realworld_article_validation.Create article) =
    let suffix = Mirage_crypto_rng_unix.getrandom 4 |> Hex.of_string |> Hex.show in
    let slug = Security.slugify article.title ^ "-" ^ suffix in
    let* created = repository.create ~author_id ~slug article in
    Support.bind_lwt created (fun _ -> get ~viewer_id:(Some author_id) slug)
  in
  let update ~user_id ~slug (Realworld_article_validation.Update update) =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun existing ->
      if existing.author.id <> user_id then
        Lwt.return (Error (App_error.Forbidden "article"))
      else
        let new_slug = Option.map Security.slugify update.Realworld.title in
        let* updated = repository.update ~author_id:user_id ~slug ~new_slug update in
        Support.bind_lwt updated (function
          | None -> Lwt.return (Error (App_error.Not_found "article"))
          | Some current_slug -> get ~viewer_id:(Some user_id) current_slug))
  in
  let delete ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun existing ->
      if existing.author.id <> user_id then
        Lwt.return (Error (App_error.Forbidden "article"))
      else repository.delete ~author_id:user_id ~slug)
  in
  let favorite ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun _ ->
      let* changed = repository.favorite ~user_id ~slug in
      Support.bind_lwt changed (fun () -> get ~viewer_id:(Some user_id) slug))
  in
  let unfavorite ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun _ ->
      let* changed = repository.unfavorite ~user_id ~slug in
      Support.bind_lwt changed (fun () -> get ~viewer_id:(Some user_id) slug))
  in
  { create; get; list = repository.list; feed = repository.feed; update; delete;
    favorite; unfavorite }
