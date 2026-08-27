let decode_article_row ~operation (row : Queries.get_article_row) =
  let open Result.Syntax in
  let parse field = Stored_value.parse ~operation ~field in
  let parse_list field = Stored_value.parse_list ~operation ~field in
  let+ slug = parse "slug" Slug.parse row.slug
  and+ title = parse "title" Article_title.parse row.title
  and+ description = parse "description" Article_description.parse row.description
  and+ body = parse "body" Article_body.parse row.body
  and+ tag_list = parse_list "tag" Article_tag.parse row.tag_list
  and+ username = parse "author.username" Username.parse row.author_username in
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

let decode_article_page ~operation rows count =
  let open Result.Syntax in
  let+ articles = Stored_value.map_list (decode_article_row ~operation) rows in
  (articles, count)

let rec add_tags database ~article_id = function
  | [] -> Lwt.return (Ok ())
  | tag :: rest ->
      let open Lwt_result.Syntax in
      let* () =
        Queries.AddArticleTag.execute database
          { article_id; tag = Article_tag.to_string tag }
      in
      add_tags database ~article_id rest

let create (database : Database.t) : Realworld_article_port.t =
  let known_article_conflict =
    Postgres_error.known_conflict ~constraints:[ ("articles_slug_key", "slug") ]
  in
  let create ~author_id ~slug (article : Realworld.new_article) =
    Database.with_transaction ~operation:Queries.CreateArticle.operation database
      (fun db ->
        let open Lwt_result.Syntax in
        let* row =
          Queries.CreateArticle.execute db
            {
              slug = Slug.to_string slug;
              title = Article_title.to_string article.title;
              description = Article_description.to_string article.description;
              body = Article_body.to_string article.body;
              author_id = User_id.to_int64 author_id;
            }
        in
        let+ () = add_tags db ~article_id:row.id article.tag_list in
        Article_id.of_int64 row.id)
    |> Lwt_result.map_error known_article_conflict
  in
  let get ~viewer_id slug =
    Database.execute_first database Queries.GetArticle.query
      { viewer_id = Option.map User_id.to_int64 viewer_id; slug = Slug.to_string slug }
      ~decode:(decode_article_row ~operation:Queries.GetArticle.operation)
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
    let open Lwt_result.Syntax in
    let* rows, (count : Queries.CountArticles.row) =
      Database.with_connection ~operation:Queries.ListArticles.operation database
        (fun db ->
          let open Lwt_result.Syntax in
          let* rows = Queries.ListArticles.execute db params in
          let+ count = Queries.CountArticles.execute db count_params in
          (rows, count))
    in
    decode_article_page ~operation:Queries.ListArticles.operation rows count.count
    |> Lwt.return
  in
  let feed ~viewer_id ~limit ~offset =
    let open Lwt_result.Syntax in
    let* rows, (count : Queries.CountFeedArticles.row) =
      Database.with_connection ~operation:Queries.FeedArticles.operation database
        (fun db ->
          let open Lwt_result.Syntax in
          let* rows =
            Queries.FeedArticles.execute db
              {
                viewer_id = User_id.to_int64 viewer_id;
                article_offset = offset;
                article_limit = limit;
              }
          in
          let+ count =
            Queries.CountFeedArticles.execute db
              { viewer_id = User_id.to_int64 viewer_id }
          in
          (rows, count))
    in
    decode_article_page ~operation:Queries.FeedArticles.operation rows count.count
    |> Lwt.return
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
    let open Lwt_result.Syntax in
    let* slug =
      Database.with_transaction ~operation:Queries.UpdateArticle.operation database
        (fun db ->
          let open Lwt_result.Syntax in
          let* updated = Queries.UpdateArticle.execute db params in
          match updated with
          | [] -> Lwt_result.return None
          | (row : Queries.UpdateArticle.row) :: _ ->
              let* () =
                match update.tag_list with
                | None -> Lwt_result.return ()
                | Some tags ->
                    let* () =
                      Queries.DeleteArticleTags.execute db { article_id = row.id }
                    in
                    add_tags db ~article_id:row.id tags
              in
              Lwt_result.return (Some row.slug))
      |> Lwt_result.map_error known_article_conflict
    in
    Stored_value.parse_option ~operation:Queries.UpdateArticle.operation ~field:"slug"
      Slug.parse slug
    |> Lwt.return
  in
  let delete ~author_id ~slug =
    Database.execute database Queries.DeleteArticle.query
      { slug = Slug.to_string slug; author_id = User_id.to_int64 author_id }
  in
  let favorite ~user_id ~slug =
    Database.execute database Queries.FavoriteArticle.query
      { user_id = User_id.to_int64 user_id; slug = Slug.to_string slug }
  in
  let unfavorite ~user_id ~slug =
    Database.execute database Queries.UnfavoriteArticle.query
      { user_id = User_id.to_int64 user_id; slug = Slug.to_string slug }
  in
  let lift operation = Lwt_result.map_error Use_case_error.of_dependency operation in
  {
    create = (fun ~author_id ~slug article -> lift (create ~author_id ~slug article));
    get = (fun ~viewer_id slug -> lift (get ~viewer_id slug));
    list = (fun ~viewer_id filters -> lift (list ~viewer_id filters));
    feed = (fun ~viewer_id ~limit ~offset -> lift (feed ~viewer_id ~limit ~offset));
    update =
      (fun ~author_id ~slug ~new_slug command ->
        lift (update ~author_id ~slug ~new_slug command));
    delete = (fun ~author_id ~slug -> lift (delete ~author_id ~slug));
    favorite = (fun ~user_id ~slug -> lift (favorite ~user_id ~slug));
    unfavorite = (fun ~user_id ~slug -> lift (unfavorite ~user_id ~slug));
  }
