open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { create : author_id:User_id.t -> Realworld_article_validation.create -> (Realworld.article, App_error.t) result Lwt.t;
    get : viewer_id:User_id.t option -> Slug.t -> (Realworld.article, App_error.t) result Lwt.t;
    list : viewer_id:User_id.t option -> Realworld.article_filters -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    feed : viewer_id:User_id.t -> limit:int32 -> offset:int32 -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    update : user_id:User_id.t -> slug:Slug.t -> Realworld_article_validation.update -> (Realworld.article, App_error.t) result Lwt.t;
    delete : user_id:User_id.t -> slug:Slug.t -> (unit, App_error.t) result Lwt.t;
    favorite : user_id:User_id.t -> slug:Slug.t -> (Realworld.article, App_error.t) result Lwt.t;
    unfavorite : user_id:User_id.t -> slug:Slug.t -> (Realworld.article, App_error.t) result Lwt.t }

let create_service (repository : Realworld_repository.articles) =
  let get ~viewer_id slug =
    let* found = Support.repository (repository.get ~viewer_id slug) in
    Lwt.return (Result.bind found (Support.require "article"))
  in
  let create ~author_id (Realworld_article_validation.Create article) =
    let slug = Slug.generate ~title:article.title in
    let* created =
      Support.repository (repository.create ~author_id ~slug article)
    in
    Support.bind_lwt created (fun _ -> get ~viewer_id:(Some author_id) slug)
  in
  let update ~user_id ~slug (Realworld_article_validation.Update update) =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun existing ->
      if not (User_id.equal existing.author.id user_id) then
        Lwt.return (Error (App_error.Forbidden "article"))
      else
        let new_slug = Option.map Slug.of_title update.Realworld_article.title in
        let* updated =
          Support.repository
            (repository.update ~author_id:user_id ~slug ~new_slug update)
        in
        Support.bind_lwt updated (function
          | None -> Lwt.return (Error (App_error.Not_found "article"))
          | Some current_slug -> get ~viewer_id:(Some user_id) current_slug))
  in
  let delete ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun existing ->
      if not (User_id.equal existing.author.id user_id) then
        Lwt.return (Error (App_error.Forbidden "article"))
      else Support.repository (repository.delete ~author_id:user_id ~slug))
  in
  let favorite ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun _ ->
      let* changed = Support.repository (repository.favorite ~user_id ~slug) in
      Support.bind_lwt changed (fun () -> get ~viewer_id:(Some user_id) slug))
  in
  let unfavorite ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun _ ->
      let* changed =
        Support.repository (repository.unfavorite ~user_id ~slug)
      in
      Support.bind_lwt changed (fun () -> get ~viewer_id:(Some user_id) slug))
  in
  { create; get;
    list = (fun ~viewer_id filters -> Support.repository (repository.list ~viewer_id filters));
    feed = (fun ~viewer_id ~limit ~offset ->
      Support.repository (repository.feed ~viewer_id ~limit ~offset));
    update; delete;
    favorite; unfavorite }
