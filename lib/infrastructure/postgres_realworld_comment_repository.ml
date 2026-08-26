let decode_comment_row ~operation (row : Queries.get_comment_row) =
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
    let open Lwt_result.Syntax in
    let* rows =
      Database.execute database Queries.GetComment.query
        {
          viewer_id = Option.map User_id.to_int64 viewer_id;
          id = Comment_id.to_int64 id;
        }
    in
    Stored_value.map_first
      (decode_comment_row ~operation:Queries.GetComment.operation)
      rows
    |> Lwt.return
  in
  let list ~viewer_id ~slug =
    let open Lwt_result.Syntax in
    let* rows =
      Database.execute database Queries.ListComments.query
        {
          viewer_id = Option.map User_id.to_int64 viewer_id;
          slug = Slug.to_string slug;
        }
    in
    Stored_value.map_list
      (decode_comment_row ~operation:Queries.ListComments.operation)
      rows
    |> Lwt.return
  in
  let delete ~author_id ~id =
    Database.execute database Queries.DeleteComment.query
      { id = Comment_id.to_int64 id; author_id = User_id.to_int64 author_id }
  in
  { create; get; list; delete }
