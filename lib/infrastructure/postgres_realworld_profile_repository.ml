let create pool : Realworld_repository.profiles =
  let get ~viewer_id username =
    Postgres_realworld_support.use pool (fun db ->
      Queries.GetProfile.execute db { viewer_id; username })
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | (row : Queries.GetProfile.row) :: _ ->
               Some Realworld.{ id = row.id; username = row.username;
                 bio = row.bio; image = row.image; following = row.following }))
  in
  let follow ~follower_id username =
    Postgres_realworld_support.use pool (fun db ->
      Queries.FollowUser.execute db { follower_id; username })
  in
  let unfollow ~follower_id username =
    Postgres_realworld_support.use pool (fun db ->
      Queries.UnfollowUser.execute db { follower_id; username })
  in
  { get; follow; unfollow }
