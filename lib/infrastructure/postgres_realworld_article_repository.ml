open Lwt.Syntax

let article_of_row ~operation (row : Queries.get_article_row) =
  let open Result.Syntax in
  let* slug = Stored_value.parse ~operation ~field:"slug" Slug.parse row.slug in
  let* title =
    Stored_value.parse ~operation ~field:"title" Article_title.parse row.title
  in
  let* description =
    Stored_value.parse ~operation ~field:"description" Article_description.parse
      row.description
  in
  let* body = Stored_value.parse ~operation ~field:"body" Article_body.parse row.body in
  let* tag_list =
    Stored_value.parse_list ~operation ~field:"tag" Article_tag.parse row.tag_list
  in
  let* username =
    Stored_value.parse ~operation ~field:"author.username" Username.parse
      row.author_username
  in
  Ok
    Realworld_article.
      {
        id = Article_id.of_int64 row.id;
        slug;
        title;
        description;
        body;
        tag_list;
        created_at = row.created_at;
        updated_at = row.updated_at;
        favorited = row.favorited;
        favorites_count = row.favorites_count;
        author =
          {
            id = User_id.of_int64 row.author_id;
            username;
            bio = row.author_bio;
            image = row.author_image;
            following = row.following;
          };
      }

let rec add_tags database ~article_id = function
  | [] -> Lwt.return (Ok ())
  | tag :: rest -> (
      let* added =
        Queries.AddArticleTag.execute database
          { article_id; tag = Article_tag.to_string tag }
      in
      match added with
      | Error _ as error -> Lwt.return error
      | Ok () -> add_tags database ~article_id rest)

let create (database : Database.t) : Realworld_article_port.t =
  let known_article_conflict =
    Postgres_error.known_conflict ~constraints:[ ("articles_slug_key", "slug") ]
  in
  let create ~author_id ~slug (article : Realworld.new_article) =
    Database.with_transaction ~operation:Queries.CreateArticle.operation database
      (fun db ->
        let* created =
          Queries.CreateArticle.execute db
            {
              slug = Slug.to_string slug;
              title = Article_title.to_string article.title;
              description = Article_description.to_string article.description;
              body = Article_body.to_string article.body;
              author_id = User_id.to_int64 author_id;
            }
        in
        match created with
        | Error _ as error -> Lwt.return error
        | Ok row ->
            let* tags = add_tags db ~article_id:row.id article.tag_list in
            Lwt.return (Result.map (fun () -> Article_id.of_int64 row.id) tags))
    |> Lwt.map (Result.map_error known_article_conflict)
  in
  let get ~viewer_id slug =
    Database.with_connection ~operation:Queries.GetArticle.operation database (fun db ->
        Queries.GetArticle.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            slug = Slug.to_string slug;
          })
    |> Lwt.map (fun result ->
        Result.bind result (function
          | [] -> Ok None
          | row :: _ ->
              article_of_row ~operation:Queries.GetArticle.operation row
              |> Result.map Option.some))
  in
  let list ~viewer_id (filters : Realworld.article_filters) =
    let params : Queries.ListArticles.params =
      {
        viewer_id = Option.map User_id.to_int64 viewer_id;
        tag = filters.tag;
        author = filters.author;
        favorited_by = filters.favorited_by;
        article_offset = filters.offset;
        article_limit = filters.limit;
      }
    in
    let count_params : Queries.CountArticles.params =
      {
        tag = filters.tag;
        author = filters.author;
        favorited_by = filters.favorited_by;
      }
    in
    Database.with_connection ~operation:Queries.ListArticles.operation database
      (fun db ->
        let* rows = Queries.ListArticles.execute db params in
        match rows with
        | Error _ as error -> Lwt.return error
        | Ok rows ->
            let* count = Queries.CountArticles.execute db count_params in
            Lwt.return (Result.map (fun count -> (rows, count)) count))
    |> Lwt.map (fun result ->
        Result.bind result (fun (rows, (count : Queries.CountArticles.row)) ->
            Stored_value.map_list
              (article_of_row ~operation:Queries.ListArticles.operation)
              rows
            |> Result.map (fun articles -> (articles, count.count))))
  in
  let feed ~viewer_id ~limit ~offset =
    Database.with_connection ~operation:Queries.FeedArticles.operation database
      (fun db ->
        let* rows =
          Queries.FeedArticles.execute db
            {
              viewer_id = User_id.to_int64 viewer_id;
              article_offset = offset;
              article_limit = limit;
            }
        in
        match rows with
        | Error _ as error -> Lwt.return error
        | Ok rows ->
            let* count =
              Queries.CountFeedArticles.execute db
                { viewer_id = User_id.to_int64 viewer_id }
            in
            Lwt.return (Result.map (fun count -> (rows, count)) count))
    |> Lwt.map (fun result ->
        Result.bind result (fun (rows, (count : Queries.CountFeedArticles.row)) ->
            Stored_value.map_list
              (article_of_row ~operation:Queries.FeedArticles.operation)
              rows
            |> Result.map (fun articles -> (articles, count.count))))
  in
  let update ~author_id ~slug ~new_slug (update : Realworld.article_update) =
    let params : Queries.UpdateArticle.params =
      {
        author_id = User_id.to_int64 author_id;
        slug = Slug.to_string slug;
        new_slug = Option.map Slug.to_string new_slug;
        title = Option.map Article_title.to_string update.title;
        description = Option.map Article_description.to_string update.description;
        body = Option.map Article_body.to_string update.body;
      }
    in
    Database.with_transaction ~operation:Queries.UpdateArticle.operation database
      (fun db ->
        let* updated = Queries.UpdateArticle.execute db params in
        match updated with
        | Error _ as error -> Lwt.return error
        | Ok [] -> Lwt.return (Ok None)
        | Ok ((row : Queries.UpdateArticle.row) :: _) ->
            let* tags =
              match update.tag_list with
              | None -> Lwt.return (Ok ())
              | Some tags -> (
                  let* deleted =
                    Queries.DeleteArticleTags.execute db { article_id = row.id }
                  in
                  match deleted with
                  | Error _ as error -> Lwt.return error
                  | Ok () -> add_tags db ~article_id:row.id tags)
            in
            Lwt.return (Result.map (fun () -> Some row.slug) tags))
    |> Lwt.map (fun result ->
        let result = Result.map_error known_article_conflict result in
        Result.bind result (function
          | None -> Ok None
          | Some slug ->
              Stored_value.parse ~operation:Queries.UpdateArticle.operation
                ~field:"slug" Slug.parse slug
              |> Result.map Option.some))
  in
  let delete ~author_id ~slug =
    Database.with_connection ~operation:Queries.DeleteArticle.operation database
      (fun db ->
        Queries.DeleteArticle.execute db
          { slug = Slug.to_string slug; author_id = User_id.to_int64 author_id })
  in
  let favorite ~user_id ~slug =
    Database.with_connection ~operation:Queries.FavoriteArticle.operation database
      (fun db ->
        Queries.FavoriteArticle.execute db
          { user_id = User_id.to_int64 user_id; slug = Slug.to_string slug })
  in
  let unfavorite ~user_id ~slug =
    Database.with_connection ~operation:Queries.UnfavoriteArticle.operation database
      (fun db ->
        Queries.UnfavoriteArticle.execute db
          { user_id = User_id.to_int64 user_id; slug = Slug.to_string slug })
  in
  { create; get; list; feed; update; delete; favorite; unfavorite }
