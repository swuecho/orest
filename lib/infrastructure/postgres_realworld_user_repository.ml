let user_of_row ~operation (row : Queries.app_user_row) =
  let open Result.Syntax in
  let* email = Stored_value.parse ~operation ~field:"email" Email.parse row.email in
  let* username =
    Stored_value.parse ~operation ~field:"username" Username.parse row.username
  in
  Ok
    Realworld_user.
      {
        id = User_id.of_int64 row.id;
        email;
        username;
        bio = row.bio;
        image = row.image;
      }

let create (database : Database.t) : Realworld_user_port.t =
  let known_user_conflict =
    Postgres_error.known_conflict
      ~constraints:
        [
          ("app_users_email_key", "email");
          ("app_users_username_key", "username");
        ]
  in
  let create ~email ~username ~password_hash =
    Database.with_connection ~operation:"users.create" database (fun db ->
        Queries.CreateAppUser.execute db
          {
            email = Email.to_string email;
            username = Username.to_string username;
            password_hash = Password_hash.to_string password_hash;
          })
    |> Lwt.map (fun result ->
           let result = Result.map_error known_user_conflict result in
           Result.bind result (user_of_row ~operation:"users.create"))
  in
  let by_email email =
    Database.with_connection ~operation:"users.by_email" database (fun db ->
        Queries.FindAppUserByEmail.execute db { email = Email.to_string email })
    |> Lwt.map (fun result ->
         Result.bind result (function
           | [] -> Ok None
           | (row : Queries.app_user_row) :: _ ->
               user_of_row ~operation:"users.by_email" row
               |> Result.map (fun user ->
                      Some
                        Realworld_user.
                          {
                            user;
                            password_hash = Password_hash.of_string row.password_hash;
                          })))
  in
  let by_id id =
    Database.with_connection ~operation:"users.by_id" database (fun db ->
        Queries.FindAppUserById.execute db { id = User_id.to_int64 id })
    |> Lwt.map (fun result ->
         Result.bind result (function
           | [] -> Ok None
           | (row : Queries.app_user_row) :: _ ->
               user_of_row ~operation:"users.by_id" row |> Result.map Option.some))
  in
  let update id (update : Realworld.user_update) =
    let params : Queries.UpdateAppUser.params =
      {
        id = User_id.to_int64 id;
        email = Option.map Email.to_string update.email;
        username = Option.map Username.to_string update.username;
        password_hash = Option.map Password_hash.to_string update.password_hash;
        set_bio = Option.is_some update.bio;
        bio = Option.join update.bio;
        set_image = Option.is_some update.image;
        image = Option.join update.image;
      }
    in
    Database.with_connection ~operation:"users.update" database (fun db ->
        Queries.UpdateAppUser.execute db params)
    |> Lwt.map
         (fun result ->
           let result = Result.map_error known_user_conflict result in
           Result.bind result (function
                | [] -> Ok None
                | (row : Queries.UpdateAppUser.row) :: _ ->
                    let open Result.Syntax in
                    let* email =
                      Stored_value.parse ~operation:"users.update" ~field:"email"
                        Email.parse row.user_email
                    in
                    let* username =
                      Stored_value.parse ~operation:"users.update" ~field:"username"
                        Username.parse row.user_username
                    in
                    Ok
                      (Some
                         Realworld_user.
                           {
                             id = User_id.of_int64 row.user_id;
                             email;
                             username;
                             bio = row.user_bio;
                             image = row.user_image;
                           })))
  in
  { create; by_email; by_id; update }
