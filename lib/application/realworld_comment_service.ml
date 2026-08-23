open Lwt_result.Syntax

module Result = Application_result

type t =
  { create : user_id:User_id.t -> slug:Slug.t -> Realworld_comment_validation.create -> (Realworld.comment, App_error.t) result Lwt.t;
    list : viewer_id:User_id.t option -> slug:Slug.t -> (Realworld.comment list, App_error.t) result Lwt.t;
    delete : user_id:User_id.t -> slug:Slug.t -> id:Comment_id.t -> (unit, App_error.t) result Lwt.t }

let create_service ~(articles : Realworld_repository.articles)
    ~(comments : Realworld_repository.comments) =
  let article ~viewer_id slug =
    let* found = Result.repository (articles.get ~viewer_id slug) in
    Lwt.return (Result.require "article" found)
  in
  let create ~user_id ~slug (Realworld_comment_validation.Create body) =
    let* _ = article ~viewer_id:(Some user_id) slug in
    let* id =
      Result.repository (comments.create ~author_id:user_id ~slug ~body)
    in
    let* found =
      Result.repository (comments.get ~viewer_id:(Some user_id) id)
    in
    Lwt.return (Result.require "comment" found)
  in
  let list ~viewer_id ~slug =
    let* _ = article ~viewer_id slug in
    Result.repository (comments.list ~viewer_id ~slug)
  in
  let delete ~user_id ~slug ~id =
    let* existing_article = article ~viewer_id:(Some user_id) slug in
    let* found =
      Result.repository (comments.get ~viewer_id:(Some user_id) id)
    in
    (match found with
     | None -> Lwt_result.fail (App_error.Not_found "comment")
     | Some comment when not (Article_id.equal comment.article_id existing_article.id) ->
         Lwt_result.fail (App_error.Not_found "comment")
     | Some comment when not (User_id.equal comment.author_id user_id) ->
         Lwt_result.fail (App_error.Forbidden "comment")
     | Some _ ->
         Result.repository (comments.delete ~author_id:user_id ~id))
  in
  { create; list; delete }
