let stored parse value =
  match parse value with Ok value -> value | Error message -> failwith message

let user_of_row (row : Queries.app_user_row) : Realworld.user =
  {
    id = User_id.of_int64 row.id;
    email = stored Email.parse row.email;
    username = stored Username.parse row.username;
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
           result |> Result.map_error known_user_conflict |> Result.map user_of_row)
  in
  let by_email email =
    Database.with_connection ~operation:"users.by_email" database (fun db ->
        Queries.FindAppUserByEmail.execute db { email = Email.to_string email })
    |> Lwt.map
         (Result.map (function
           | [] -> None
           | row :: _ ->
               Some
                 Realworld_user.
                   {
                     user = user_of_row row;
                     password_hash = Password_hash.of_string row.password_hash;
                   }))
  in
  let by_id id =
    Database.with_connection ~operation:"users.by_id" database (fun db ->
        Queries.FindAppUserById.execute db { id = User_id.to_int64 id })
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (user_of_row row)))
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
           result |> Result.map_error known_user_conflict
           |> Result.map (function
                | [] -> None
                | (row : Queries.UpdateAppUser.row) :: _ ->
                    Some
                      Realworld_user.
                        {
                          id = User_id.of_int64 row.user_id;
                          email = stored Email.parse row.user_email;
                          username = stored Username.parse row.user_username;
                          bio = row.user_bio;
                          image = row.user_image;
                        }))
  in
  { create; by_email; by_id; update }
