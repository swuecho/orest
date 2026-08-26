let stored parse value =
  match parse value with Ok value -> value | Error message -> failwith message

let create (database : Database.t) : Realworld_profile_port.t =
  let get ~viewer_id username =
    Database.with_connection ~operation:"profiles.get" database (fun db ->
        Queries.GetProfile.execute db
          {
            viewer_id = Option.map User_id.to_int64 viewer_id;
            username = Username.to_string username;
          })
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | (row : Queries.GetProfile.row) :: _ ->
               Some
                 Realworld_profile.
                   {
                     id = User_id.of_int64 row.id;
                     username = stored Username.parse row.username;
                     bio = row.bio;
                     image = row.image;
                     following = row.following;
                   }))
  in
  let follow ~follower_id username =
    Database.with_connection ~operation:"profiles.follow" database (fun db ->
        Queries.FollowUser.execute db
          {
            follower_id = User_id.to_int64 follower_id;
            username = Username.to_string username;
          })
  in
  let unfollow ~follower_id username =
    Database.with_connection ~operation:"profiles.unfollow" database (fun db ->
        Queries.UnfollowUser.execute db
          {
            follower_id = User_id.to_int64 follower_id;
            username = Username.to_string username;
          })
  in
  { get; follow; unfollow }
