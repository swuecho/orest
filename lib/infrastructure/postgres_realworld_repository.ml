open Lwt.Syntax

module Runtime = Sqlc_ocaml_runtime_lwt

let database_error error =
  App_error.Repository_failure (Caqti_error.show error)

let map_result result = Result.map_error database_error result

let user_of_row (row : Queries.app_user_row) : Realworld.user =
  { id = row.id;
    email = row.email;
    username = row.username;
    password_hash = row.password_hash;
    bio = row.bio;
    image = row.image }

let article_of_row (row : Queries.get_article_row) : Realworld.article =
  { id = row.id;
    slug = row.slug;
    title = row.title;
    description = row.description;
    body = row.body;
    tag_list = row.tag_list;
    created_at = row.created_at;
    updated_at = row.updated_at;
    favorited = row.favorited;
    favorites_count = row.favorites_count;
    author =
      { id = row.author_id;
        username = row.author_username;
        bio = row.author_bio;
        image = row.author_image;
        following = row.following } }

let comment_of_row (row : Queries.get_comment_row) : Realworld.comment =
  { id = row.id;
    article_id = row.article_id;
    author_id = row.author_id;
    body = row.body;
    created_at = row.created_at;
    updated_at = row.updated_at;
    author =
      { id = row.author_id;
        username = row.author_username;
        bio = row.author_bio;
        image = row.author_image;
        following = row.following } }

let create pool : Realworld_repository.t =
  let use operation = Runtime.Database.use pool operation in
  let transaction operation database =
    let module Database = (val database : Caqti_lwt.CONNECTION) in
    Database.with_transaction (fun () -> operation database)
  in
  let rec add_tags database ~article_id = function
    | [] -> Lwt.return (Ok ())
    | tag :: rest ->
        let* added = Queries.AddArticleTag.execute database { article_id; tag } in
        (match added with
         | Error _ as error -> Lwt.return error
         | Ok () -> add_tags database ~article_id rest)
  in
  let create_user ~email ~username ~password_hash =
    use (fun db -> Queries.CreateAppUser.execute db { email; username; password_hash })
    |> Lwt.map map_result |> Lwt.map (Result.map user_of_row)
  in
  let user_by_email email =
    use (fun db -> Queries.FindAppUserByEmail.execute db { email })
    |> Lwt.map map_result
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (user_of_row row)))
  in
  let user_by_id id =
    use (fun db -> Queries.FindAppUserById.execute db { id })
    |> Lwt.map map_result
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (user_of_row row)))
  in
  let update_user id (update : Realworld.user_update) =
    let params : Queries.UpdateAppUser.params =
      { id;
        email = update.email;
        username = update.username;
        password_hash = update.password_hash;
        set_bio = Option.is_some update.bio;
        bio = Option.join update.bio;
        set_image = Option.is_some update.image;
        image = Option.join update.image }
    in
    use (fun db -> Queries.UpdateAppUser.execute db params)
    |> Lwt.map map_result
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | (row : Queries.UpdateAppUser.row) :: _ ->
               Some Realworld.{ id = row.user_id; email = row.user_email;
                 username = row.user_username; password_hash = row.user_password_hash;
                 bio = row.user_bio; image = row.user_image }))
  in
  let profile ~viewer_id username =
    use (fun db -> Queries.GetProfile.execute db { viewer_id; username })
    |> Lwt.map map_result
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | (row : Queries.GetProfile.row) :: _ ->
               Some Realworld.{ id = row.id; username = row.username; bio = row.bio; image = row.image; following = row.following }))
  in
  let follow ~follower_id username =
    use (fun db -> Queries.FollowUser.execute db { follower_id; username }) |> Lwt.map map_result
  in
  let unfollow ~follower_id username =
    use (fun db -> Queries.UnfollowUser.execute db { follower_id; username }) |> Lwt.map map_result
  in
  let create_article ~author_id ~slug (article : Realworld.new_article) =
    use (transaction (fun db ->
        let* created =
          Queries.CreateArticle.execute db
            { slug; title = article.title; description = article.description; body = article.body; author_id }
        in
        match created with
        | Error _ as error -> Lwt.return error
        | Ok row ->
            let* tags = add_tags db ~article_id:row.id article.tag_list in
            Lwt.return (Result.map (fun () -> row.id) tags)))
    |> Lwt.map map_result
  in
  let article ~viewer_id slug =
    use (fun db -> Queries.GetArticle.execute db { viewer_id; slug })
    |> Lwt.map map_result
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (article_of_row row)))
  in
  let list_articles ~viewer_id (filters : Realworld.article_filters) =
    let params : Queries.ListArticles.params =
      { viewer_id; tag = filters.tag; author = filters.author;
        favorited_by = filters.favorited_by; article_offset = filters.offset;
        article_limit = filters.limit }
    in
    let count_params : Queries.CountArticles.params =
      { tag = filters.tag; author = filters.author; favorited_by = filters.favorited_by }
    in
    use (fun db ->
        let* rows = Queries.ListArticles.execute db params in
        match rows with
        | Error _ as error -> Lwt.return error
        | Ok rows ->
            let* count = Queries.CountArticles.execute db count_params in
            Lwt.return
              (Result.map
                 (fun (count : Queries.CountArticles.row) ->
                   List.map article_of_row rows, count.count)
                 count))
    |> Lwt.map map_result
  in
  let feed ~viewer_id ~limit ~offset =
    use (fun db ->
        let* rows =
          Queries.FeedArticles.execute db
            { viewer_id; article_offset = offset; article_limit = limit }
        in
        match rows with
        | Error _ as error -> Lwt.return error
        | Ok rows ->
            let* count = Queries.CountFeedArticles.execute db { viewer_id } in
            Lwt.return
              (Result.map
                 (fun (count : Queries.CountFeedArticles.row) ->
                   List.map article_of_row rows, count.count)
                 count))
    |> Lwt.map map_result
  in
  let update_article ~author_id ~slug ~new_slug (update : Realworld.article_update) =
    let params : Queries.UpdateArticle.params =
      { author_id; slug; new_slug; title = update.title;
        description = update.description; body = update.body }
    in
    use (transaction (fun db ->
        let* updated = Queries.UpdateArticle.execute db params in
        match updated with
        | Error _ as error -> Lwt.return error
        | Ok [] -> Lwt.return (Ok None)
        | Ok ((row : Queries.UpdateArticle.row) :: _) ->
            let* tags =
              match update.tag_list with
              | None -> Lwt.return (Ok ())
              | Some tags ->
                  let* deleted =
                    Queries.DeleteArticleTags.execute db { article_id = row.id }
                  in
                  (match deleted with
                   | Error _ as error -> Lwt.return error
                   | Ok () -> add_tags db ~article_id:row.id tags)
            in
            Lwt.return (Result.map (fun () -> Some row.slug) tags)))
    |> Lwt.map map_result
  in
  let delete_article ~author_id ~slug =
    use (fun db -> Queries.DeleteArticle.execute db { slug; author_id }) |> Lwt.map map_result
  in
  let favorite ~user_id ~slug =
    use (fun db -> Queries.FavoriteArticle.execute db { user_id; slug }) |> Lwt.map map_result
  in
  let unfavorite ~user_id ~slug =
    use (fun db -> Queries.UnfavoriteArticle.execute db { user_id; slug }) |> Lwt.map map_result
  in
  let create_comment ~author_id ~slug ~body =
    use (fun db -> Queries.CreateComment.execute db { author_id; slug; body })
    |> Lwt.map map_result
    |> Lwt.map (Result.map (fun (row : Queries.CreateComment.row) -> row.id))
  in
  let comment ~viewer_id id =
    use (fun db -> Queries.GetComment.execute db { viewer_id; id })
    |> Lwt.map map_result
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (comment_of_row row)))
  in
  let comments ~viewer_id ~slug =
    use (fun db -> Queries.ListComments.execute db { viewer_id; slug })
    |> Lwt.map map_result |> Lwt.map (Result.map (List.map comment_of_row))
  in
  let delete_comment ~author_id ~id =
    use (fun db -> Queries.DeleteComment.execute db { id; author_id }) |> Lwt.map map_result
  in
  let tags () =
    use (fun db -> Queries.ListTags.execute db ())
    |> Lwt.map map_result
    |> Lwt.map
         (Result.map (List.map (fun (row : Queries.ListTags.row) -> row.tag)))
  in
  { Realworld_repository.users =
      { create = create_user;
        by_email = user_by_email;
        by_id = user_by_id;
        update = update_user };
    profiles = { get = profile; follow; unfollow };
    articles =
      { create = create_article;
        get = article;
        list = list_articles;
        feed;
        update = update_article;
        delete = delete_article;
        favorite;
        unfavorite };
    comments =
      { create = create_comment;
        get = comment;
        list = comments;
        delete = delete_comment };
    tags = { list = tags } }
