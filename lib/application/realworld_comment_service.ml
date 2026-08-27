open Lwt_result.Syntax

type t = {
  create :
    user_id:User_id.t ->
    slug:Slug.t ->
    Comment_body.t ->
    (Realworld.comment, Use_case_error.t) result Lwt.t;
  list :
    viewer_id:User_id.t option ->
    slug:Slug.t ->
    (Realworld.comment list, Use_case_error.t) result Lwt.t;
  delete :
    user_id:User_id.t ->
    slug:Slug.t ->
    id:Comment_id.t ->
    (unit, Use_case_error.t) result Lwt.t;
}

let create ~find_article ~(comments : Realworld_comment_port.t) =
  let article ~viewer_id slug =
    find_article ~viewer_id slug |> Use_case_error.required ~resource:"article"
  in
  let create ~user_id ~slug body =
    let* _ = article ~viewer_id:(Some user_id) slug in
    let* id = comments.create ~author_id:user_id ~slug ~body in
    comments.get ~viewer_id:(Some user_id) id
    |> Use_case_error.required ~resource:"comment"
  in
  let list ~viewer_id ~slug =
    let* _ = article ~viewer_id slug in
    comments.list ~viewer_id ~slug
  in
  let delete ~user_id ~slug ~id =
    let* (existing_article : Realworld.article) =
      article ~viewer_id:(Some user_id) slug
    in
    let* comment =
      comments.get ~viewer_id:(Some user_id) id
      |> Use_case_error.required ~resource:"comment"
    in
    if not (Realworld_comment.belongs_to_article existing_article comment) then
      Lwt_result.fail (Use_case_error.Not_found "comment")
    else if not (Realworld_comment.can_be_deleted_by user_id comment) then
      Lwt_result.fail (Use_case_error.Forbidden "comment")
    else comments.delete ~author_id:user_id ~id
  in
  { create; list; delete }
