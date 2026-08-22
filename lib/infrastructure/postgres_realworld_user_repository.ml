let user_of_row (row : Queries.app_user_row) : Realworld.user =
  { id = row.id;
    email = row.email;
    username = row.username;
    password_hash = row.password_hash;
    bio = row.bio;
    image = row.image }

let create pool : Realworld_repository.users =
  let create ~email ~username ~password_hash =
    Postgres_realworld_support.use pool (fun db ->
      Queries.CreateAppUser.execute db { email; username; password_hash })
    |> Lwt.map (Result.map user_of_row)
  in
  let by_email email =
    Postgres_realworld_support.use pool (fun db ->
      Queries.FindAppUserByEmail.execute db { email })
    |> Lwt.map
         (Result.map (function [] -> None | row :: _ -> Some (user_of_row row)))
  in
  let by_id id =
    Postgres_realworld_support.use pool (fun db ->
      Queries.FindAppUserById.execute db { id })
    |> Lwt.map
         (Result.map (function [] -> None | row :: _ -> Some (user_of_row row)))
  in
  let update id (update : Realworld.user_update) =
    let params : Queries.UpdateAppUser.params =
      { id;
        email = update.email;
        username = update.username;
        password_hash = update.password_hash;
        set_bio = Option.is_some update.bio;
        bio = Option.join update.bio;
        set_image = Option.is_some update.image;
        image = Option.join update.image }
    in
    Postgres_realworld_support.use pool (fun db ->
      Queries.UpdateAppUser.execute db params)
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | (row : Queries.UpdateAppUser.row) :: _ ->
               Some Realworld.{ id = row.user_id; email = row.user_email;
                 username = row.user_username;
                 password_hash = row.user_password_hash;
                 bio = row.user_bio; image = row.user_image }))
  in
  { create; by_email; by_id; update }
