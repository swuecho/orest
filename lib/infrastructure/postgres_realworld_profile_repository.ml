let decode_profile_row (row : Queries.GetProfile.row) =
  let open Result.Syntax in
  let stored = Stored_value.decoder ~operation:Queries.GetProfile.operation in
  let+ username =
    Stored_value.parse stored ~field:"username" Username.parse row.username
  in
  Realworld_profile.
    {
      id = User_id.of_int64 row.id;
      username;
      bio = row.bio;
      image = row.image;
      following = row.following;
    }

let create (database : Database.t) : Realworld_profile_port.t =
  let get ~viewer_id username =
    Database.execute_first database Queries.GetProfile.query
      {
        viewer_id = Option.map User_id.to_int64 viewer_id;
        username = Username.to_string username;
      }
      ~decode:decode_profile_row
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
