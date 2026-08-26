let decode_profile_row (row : Queries.GetProfile.row) =
  let open Result.Syntax in
  let+ username =
    Stored_value.parse ~operation:Queries.GetProfile.operation ~field:"username"
      Username.parse row.username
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
    let open Lwt_result.Syntax in
    let* rows =
      Database.execute database Queries.GetProfile.query
        {
          viewer_id = Option.map User_id.to_int64 viewer_id;
          username = Username.to_string username;
        }
    in
    Stored_value.map_first decode_profile_row rows |> Lwt.return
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
