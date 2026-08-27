let decode_comment_row ~operation (row : Queries.get_comment_row) =
  let open Result.Syntax in
  let parse field = Stored_value.parse ~operation ~field in
  let* body = parse "comment.body" Comment_body.parse row.body in
  let* username = parse "author.username" Username.parse row.author_username in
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
    Database.execute database Queries.CreateComment.query
      {
        author_id = User_id.to_int64 author_id;
        slug = Slug.to_string slug;
        body = Comment_body.to_string body;
      }
    |> Lwt_result.map (fun (row : Queries.CreateComment.row) ->
        Comment_id.of_int64 row.id)
  in
  let get ~viewer_id id =
    Database.execute_first database Queries.GetComment.query
      { viewer_id = Option.map User_id.to_int64 viewer_id; id = Comment_id.to_int64 id }
      ~decode:(decode_comment_row ~operation:Queries.GetComment.operation)
  in
  let list ~viewer_id ~slug =
    Database.execute_list database Queries.ListComments.query
      { viewer_id = Option.map User_id.to_int64 viewer_id; slug = Slug.to_string slug }
      ~decode:(decode_comment_row ~operation:Queries.ListComments.operation)
  in
  let delete ~author_id ~id =
    Database.execute database Queries.DeleteComment.query
      { id = Comment_id.to_int64 id; author_id = User_id.to_int64 author_id }
  in
  let lift operation = Lwt_result.map_error Use_case_error.of_dependency operation in
  {
    create = (fun ~author_id ~slug ~body -> lift (create ~author_id ~slug ~body));
    get = (fun ~viewer_id id -> lift (get ~viewer_id id));
    list = (fun ~viewer_id ~slug -> lift (list ~viewer_id ~slug));
    delete = (fun ~author_id ~id -> lift (delete ~author_id ~id));
  }
