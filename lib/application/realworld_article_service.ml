open Lwt_result.Syntax

module Result = Application_result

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
    let* found = Result.repository (repository.get ~viewer_id slug) in
    Lwt.return (Result.require "article" found)
  in
  let create ~author_id (Realworld_article_validation.Create article) =
    let slug = Slug.generate ~title:article.title in
    let* _ =
      Result.repository (repository.create ~author_id ~slug article)
    in
    get ~viewer_id:(Some author_id) slug
  in
  let update ~user_id ~slug (Realworld_article_validation.Update update) =
    let* existing = get ~viewer_id:(Some user_id) slug in
    if not (User_id.equal existing.author.id user_id) then
      Lwt_result.fail (App_error.Forbidden "article")
    else
      let new_slug = Option.map Slug.of_title update.Realworld_article.title in
      let* updated =
        Result.repository
          (repository.update ~author_id:user_id ~slug ~new_slug update)
      in
      (match updated with
       | None -> Lwt_result.fail (App_error.Not_found "article")
       | Some current_slug -> get ~viewer_id:(Some user_id) current_slug)
  in
  let delete ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    if not (User_id.equal existing.author.id user_id) then
      Lwt_result.fail (App_error.Forbidden "article")
    else Result.repository (repository.delete ~author_id:user_id ~slug)
  in
  let favorite ~user_id ~slug =
    let* _ = get ~viewer_id:(Some user_id) slug in
    let* () = Result.repository (repository.favorite ~user_id ~slug) in
    get ~viewer_id:(Some user_id) slug
  in
  let unfavorite ~user_id ~slug =
    let* _ = get ~viewer_id:(Some user_id) slug in
    let* () = Result.repository (repository.unfavorite ~user_id ~slug) in
    get ~viewer_id:(Some user_id) slug
  in
  { create; get;
    list = (fun ~viewer_id filters -> Result.repository (repository.list ~viewer_id filters));
    feed = (fun ~viewer_id ~limit ~offset ->
      Result.repository (repository.feed ~viewer_id ~limit ~offset));
    update; delete;
    favorite; unfavorite }
