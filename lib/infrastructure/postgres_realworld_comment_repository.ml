let comment_of_row ~operation (row : Queries.get_comment_row) =
  let open Result.Syntax in
  let* body =
    Stored_value.parse ~operation ~field:"comment.body" Comment_body.parse row.body
  in
  let* username =
    Stored_value.parse ~operation ~field:"author.username" Username.parse
      row.author_username
  in
  Ok
    Realworld_comment.
      {
        id = Comment_id.of_int64 row.id;
        article_id = Article_id.of_int64 row.article_id;
        author_id = User_id.of_int64 row.author_id;
        body;
        created_at = row.created_at;
        updated_at = row.updated_at;
        author =
          {
            id = User_id.of_int64 row.author_id;
            username;
            bio = row.author_bio;
            image = row.author_image;
            following = row.following;
          };
      }

let create (database : Database.t) : Realworld_comment_port.t =
  let create ~author_id ~slug ~body =
    Database.with_connection ~operation:Queries.CreateComment.operation database
      (fun db ->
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
    Database.with_connection ~operation:Queries.GetComment.operation database (fun db ->
        Queries.GetComment.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            id = Comment_id.to_int64 id;
          })
    |> Lwt.map (fun result ->
        Result.bind result (function
          | [] -> Ok None
          | row :: _ ->
              comment_of_row ~operation:Queries.GetComment.operation row
              |> Result.map Option.some))
  in
  let list ~viewer_id ~slug =
    Database.with_connection ~operation:Queries.ListComments.operation database
      (fun db ->
        Queries.ListComments.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            slug = Slug.to_string slug;
          })
    |> Lwt.map (fun result ->
        Result.bind result
          (Stored_value.map_list
             (comment_of_row ~operation:Queries.ListComments.operation)))
  in
  let delete ~author_id ~id =
    Database.with_connection ~operation:Queries.DeleteComment.operation database
      (fun db ->
        Queries.DeleteComment.execute db
          { id = Comment_id.to_int64 id; author_id = User_id.to_int64 author_id })
  in
  { create; get; list; delete }
