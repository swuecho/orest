let create (database : Database.t) : Realworld_profile_port.t =
  let get ~viewer_id username =
    Database.execute database Queries.GetProfile.query
      {
        viewer_id = Option.map User_id.to_int64 viewer_id;
        username = Username.to_string username;
      }
    |> Lwt.map (fun result ->
        Result.bind result
          (Stored_value.map_first (fun (row : Queries.GetProfile.row) ->
               let open Result.Syntax in
               let+ username =
                 Stored_value.parse ~operation:Queries.GetProfile.operation
                   ~field:"username" Username.parse row.username
               in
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
    Database.execute database Queries.FollowUser.query
      {
        follower_id = User_id.to_int64 follower_id;
        username = Username.to_string username;
      }
  in
  let unfollow ~follower_id username =
    Database.execute database Queries.UnfollowUser.query
      {
        follower_id = User_id.to_int64 follower_id;
        username = Username.to_string username;
      }
  in
  { get; follow; unfollow }
