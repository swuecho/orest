open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { create : user_id:User_id.t -> slug:Slug.t -> Realworld_comment_validation.create -> (Realworld.comment, App_error.t) result Lwt.t;
    list : viewer_id:User_id.t option -> slug:Slug.t -> (Realworld.comment list, App_error.t) result Lwt.t;
    delete : user_id:User_id.t -> slug:Slug.t -> id:Comment_id.t -> (unit, App_error.t) result Lwt.t }

let create_service ~(articles : Realworld_repository.articles)
    ~(comments : Realworld_repository.comments) =
  let article ~viewer_id slug =
    let* found = Support.repository (articles.get ~viewer_id slug) in
    Lwt.return (Result.bind found (Support.require "article"))
  in
  let create ~user_id ~slug (Realworld_comment_validation.Create body) =
    let* existing = article ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing (fun _ ->
      let* created =
        Support.repository (comments.create ~author_id:user_id ~slug ~body)
      in
      Support.bind_lwt created (fun id ->
        let* found =
          Support.repository (comments.get ~viewer_id:(Some user_id) id)
        in
        Lwt.return (Result.bind found (Support.require "comment"))))
  in
  let list ~viewer_id ~slug =
    let* existing = article ~viewer_id slug in
    Support.bind_lwt existing (fun _ ->
      Support.repository (comments.list ~viewer_id ~slug))
  in
  let delete ~user_id ~slug ~id =
    let* existing_article = article ~viewer_id:(Some user_id) slug in
    Support.bind_lwt existing_article (fun existing_article ->
      let* found =
        Support.repository (comments.get ~viewer_id:(Some user_id) id)
      in
      Support.bind_lwt found (function
        | None -> Lwt.return (Error (App_error.Not_found "comment"))
        | Some comment when not (Article_id.equal comment.article_id existing_article.id) ->
            Lwt.return (Error (App_error.Not_found "comment"))
        | Some comment when not (User_id.equal comment.author_id user_id) ->
            Lwt.return (Error (App_error.Forbidden "comment"))
        | Some _ ->
            Support.repository (comments.delete ~author_id:user_id ~id)))
  in
  { create; list; delete }
