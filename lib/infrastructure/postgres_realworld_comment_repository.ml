let stored parse value =
  match parse value with Ok value -> value | Error message -> failwith message

let comment_of_row (row : Queries.get_comment_row) : Realworld.comment =
  {
    id = Comment_id.of_int64 row.id;
    article_id = Article_id.of_int64 row.article_id;
    author_id = User_id.of_int64 row.author_id;
    body = stored Comment_body.parse row.body;
    created_at = row.created_at;
    updated_at = row.updated_at;
    author =
      {
        id = User_id.of_int64 row.author_id;
        username = stored Username.parse row.author_username;
        bio = row.author_bio;
        image = row.author_image;
        following = row.following;
      };
  }

let create (database : Database.t) : Realworld_comment_port.t =
  let create ~author_id ~slug ~body =
    Database.with_connection ~operation:"comments.create" database (fun db ->
        Queries.CreateComment.execute db
          {
            author_id = User_id.to_int64 author_id;
            slug = Slug.to_string slug;
            body = Comment_body.to_string body;
          })
    |> Lwt.map
         (Result.map (fun (row : Queries.CreateComment.row) ->
              Comment_id.of_int64 row.id))
  in
  let get ~viewer_id id =
    Database.with_connection ~operation:"comments.get" database (fun db ->
        Queries.GetComment.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            id = Comment_id.to_int64 id;
          })
    |> Lwt.map
         (Result.map (function [] -> None | row :: _ -> Some (comment_of_row row)))
  in
  let list ~viewer_id ~slug =
    Database.with_connection ~operation:"comments.list" database (fun db ->
        Queries.ListComments.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            slug = Slug.to_string slug;
          })
    |> Lwt.map (Result.map (List.map comment_of_row))
  in
  let delete ~author_id ~id =
    Database.with_connection ~operation:"comments.delete" database (fun db ->
        Queries.DeleteComment.execute db
          { id = Comment_id.to_int64 id; author_id = User_id.to_int64 author_id })
  in
  { create; get; list; delete }
