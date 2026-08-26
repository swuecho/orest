let create (database : Database.t) : Realworld_profile_port.t =
  let get ~viewer_id username =
    Database.with_connection ~operation:Queries.GetProfile.operation database (fun db ->
        Queries.GetProfile.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            username = Username.to_string username;
          })
    |> Lwt.map (fun result ->
        Result.bind result (function
          | [] -> Ok None
          | (row : Queries.GetProfile.row) :: _ ->
              Stored_value.parse ~operation:Queries.GetProfile.operation
                ~field:"username" Username.parse row.username
              |> Result.map (fun username ->
                  Some
                    Realworld_profile.
                      {
                        id = User_id.of_int64 row.id;
                        username;
                        bio = row.bio;
                        image = row.image;
                        following = row.following;
                      })))
  in
  let follow ~follower_id username =
    Database.with_connection ~operation:Queries.FollowUser.operation database (fun db ->
        Queries.FollowUser.execute db
          {
            follower_id = User_id.to_int64 follower_id;
            username = Username.to_string username;
          })
  in
  let unfollow ~follower_id username =
    Database.with_connection ~operation:Queries.UnfollowUser.operation database
      (fun db ->
        Queries.UnfollowUser.execute db
          {
            follower_id = User_id.to_int64 follower_id;
            username = Username.to_string username;
          })
  in
  { get; follow; unfollow }
