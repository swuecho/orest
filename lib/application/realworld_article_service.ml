open Lwt_result.Syntax

type t = {
  create :
    author_id:User_id.t ->
    Realworld.new_article ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  get :
    viewer_id:User_id.t option ->
    Slug.t ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  list :
    viewer_id:User_id.t option ->
    Realworld.article_filters ->
    (Realworld.article list * int64, Use_case_error.t) result Lwt.t;
  feed :
    viewer_id:User_id.t ->
    limit:int32 ->
    offset:int32 ->
    (Realworld.article list * int64, Use_case_error.t) result Lwt.t;
  update :
    user_id:User_id.t ->
    slug:Slug.t ->
    Realworld.article_update ->
    (Realworld.article, Use_case_error.t) result Lwt.t;
  delete : user_id:User_id.t -> slug:Slug.t -> (unit, Use_case_error.t) result Lwt.t;
  favorite :
    user_id:User_id.t -> slug:Slug.t -> (Realworld.article, Use_case_error.t) result Lwt.t;
  unfavorite :
    user_id:User_id.t -> slug:Slug.t -> (Realworld.article, Use_case_error.t) result Lwt.t;
}

let create ~(randomness : Runtime.Randomness.t)
    (repository : Realworld_article_port.t) =
  let get ~viewer_id slug =
    repository.get ~viewer_id slug |> Use_case_error.required ~resource:"article"
  in
  let create ~author_id (article : Realworld.new_article) =
    let suffix =
      Runtime.Randomness.bytes randomness 4 |> Hex.of_string |> Hex.show
    in
    let slug =
      Slug.with_suffix ~title:(Article_title.to_string article.title) ~suffix
    in
    let* _ = repository.create ~author_id ~slug article in
    get ~viewer_id:(Some author_id) slug
  in
  let update ~user_id ~slug (update : Realworld.article_update) =
    let* existing = get ~viewer_id:(Some user_id) slug in
    if not (Realworld_article.can_be_modified_by user_id existing) then
      Lwt_result.fail (Use_case_error.Forbidden "article")
    else
      let new_slug =
        Option.map
          (fun title -> Slug.of_title (Article_title.to_string title))
          update.Realworld_article.title
      in
      let* current_slug =
        repository.update ~author_id:user_id ~slug ~new_slug update
        |> Use_case_error.required ~resource:"article"
      in
      get ~viewer_id:(Some user_id) current_slug
  in
  let delete ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    if not (Realworld_article.can_be_modified_by user_id existing) then
      Lwt_result.fail (Use_case_error.Forbidden "article")
    else repository.delete ~author_id:user_id ~slug
  in
  let favorite ~user_id ~slug =
    let* _ = get ~viewer_id:(Some user_id) slug in
    let* () = repository.favorite ~user_id ~slug in
    get ~viewer_id:(Some user_id) slug
  in
  let unfavorite ~user_id ~slug =
    let* _ = get ~viewer_id:(Some user_id) slug in
    let* () = repository.unfavorite ~user_id ~slug in
    get ~viewer_id:(Some user_id) slug
  in
  {
    create;
    get;
    list = repository.list;
    feed = repository.feed;
    update;
    delete;
    favorite;
    unfavorite;
  }
