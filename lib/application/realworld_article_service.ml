open App_effect.Syntax

type t = {
  create :
    author_id:User_id.t ->
    Realworld.new_article ->
    Realworld_article_view.t App_effect.t;
  get : viewer_id:User_id.t option -> Slug.t -> Realworld_article_view.t App_effect.t;
  list :
    viewer_id:User_id.t option ->
    Realworld.article_filters ->
    (Realworld_article_view.t list * int64) App_effect.t;
  feed :
    viewer_id:User_id.t ->
    Pagination.t ->
    (Realworld_article_view.t list * int64) App_effect.t;
  update :
    user_id:User_id.t ->
    slug:Slug.t ->
    Realworld.article_update ->
    Realworld_article_view.t App_effect.t;
  delete : user_id:User_id.t -> slug:Slug.t -> unit App_effect.t;
  favorite : user_id:User_id.t -> slug:Slug.t -> Realworld_article_view.t App_effect.t;
  unfavorite : user_id:User_id.t -> slug:Slug.t -> Realworld_article_view.t App_effect.t;
}

let create ~(randomness : Runtime.Randomness.t) (repository : Realworld_article_port.t)
    =
  let get ~viewer_id slug =
    repository.get ~viewer_id slug |> Application_result.required ~resource:"article"
  in
  let create ~author_id (article : Realworld.new_article) =
    let suffix = Runtime.Randomness.bytes randomness 4 |> Hex.of_string |> Hex.show in
    let slug =
      Slug.with_suffix ~title:(Article_title.to_string article.title) ~suffix
    in
    let* _ = repository.create ~author_id ~slug article in
    get ~viewer_id:(Some author_id) slug
  in
  let update ~user_id ~slug (update : Realworld.article_update) =
    let* existing = get ~viewer_id:(Some user_id) slug in
    let* authorization =
      Mutation_authorization.article ~actor:user_id existing |> App_effect.of_result
    in
    let author_id = Mutation_authorization.article_actor authorization in
    let new_slug =
      Option.map
        (fun title -> Slug.of_title (Article_title.to_string title))
        update.Realworld_article.title
    in
    let* outcome = repository.update ~author_id ~slug ~new_slug update in
    match outcome with
    | Realworld_article_port.Not_found ->
        App_effect.fail (App_error.Not_found "article")
    | Updated current_slug -> get ~viewer_id:(Some user_id) current_slug
  in
  let delete ~user_id ~slug =
    let* existing = get ~viewer_id:(Some user_id) slug in
    let* authorization =
      Mutation_authorization.article ~actor:user_id existing |> App_effect.of_result
    in
    repository.delete
      ~author_id:(Mutation_authorization.article_actor authorization)
      ~slug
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
