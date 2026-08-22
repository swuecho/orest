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

let create pool : Realworld_repository.comments =
  let create ~author_id ~slug ~body =
    Postgres_realworld_support.use pool (fun db ->
      Queries.CreateComment.execute db { author_id; slug; body })
    |> Lwt.map (Result.map (fun (row : Queries.CreateComment.row) -> row.id))
  in
  let get ~viewer_id id =
    Postgres_realworld_support.use pool (fun db ->
      Queries.GetComment.execute db { viewer_id; id })
    |> Lwt.map
         (Result.map (function [] -> None | row :: _ -> Some (comment_of_row row)))
  in
  let list ~viewer_id ~slug =
    Postgres_realworld_support.use pool (fun db ->
      Queries.ListComments.execute db { viewer_id; slug })
    |> Lwt.map (Result.map (List.map comment_of_row))
  in
  let delete ~author_id ~id =
    Postgres_realworld_support.use pool (fun db ->
      Queries.DeleteComment.execute db { id; author_id })
  in
  { create; get; list; delete }
