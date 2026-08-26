let decode_user_row ~operation (row : Queries.app_user_row) =
  let open Result.Syntax in
  let stored = Stored_value.decoder ~operation in
  let* email = Stored_value.parse stored ~field:"email" Email.parse row.email in
  let* username =
    Stored_value.parse stored ~field:"username" Username.parse row.username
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

let decode_updated_user_row (row : Queries.UpdateAppUser.row) =
  let open Result.Syntax in
  let stored = Stored_value.decoder ~operation:Queries.UpdateAppUser.operation in
  let+ email = Stored_value.parse stored ~field:"email" Email.parse row.user_email
  and+ username =
    Stored_value.parse stored ~field:"username" Username.parse row.user_username
  in
  Realworld_user.
    {
      id = User_id.of_int64 row.user_id;
      email;
      username;
      bio = row.user_bio;
      image = row.user_image;
    }

let decode_user_with_password_row (row : Queries.app_user_row) =
  let open Result.Syntax in
  let+ user = decode_user_row ~operation:Queries.FindAppUserByEmail.operation row in
  Realworld_user.{ user; password_hash = Password_hash.of_string row.password_hash }

let create (database : Database.t) : Realworld_user_port.t =
  let known_user_conflict =
    Postgres_error.known_conflict
      ~constraints:
        [ ("app_users_email_key", "email"); ("app_users_username_key", "username") ]
  in
  let create ~email ~username ~password_hash =
    Database.execute_one database Queries.CreateAppUser.query
      {
        email = Email.to_string email;
        username = Username.to_string username;
        password_hash = Password_hash.to_string password_hash;
      }
      ~decode:(decode_user_row ~operation:Queries.CreateAppUser.operation)
    |> Lwt_result.map_error known_user_conflict
  in
  let by_email email =
    Database.execute_first database Queries.FindAppUserByEmail.query
      { email = Email.to_string email }
      ~decode:decode_user_with_password_row
  in
  let by_id id =
    Database.execute_first database Queries.FindAppUserById.query
      { id = User_id.to_int64 id }
      ~decode:(decode_user_row ~operation:Queries.FindAppUserById.operation)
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
    Database.execute_first database Queries.UpdateAppUser.query params
      ~decode:decode_updated_user_row
    |> Lwt_result.map_error known_user_conflict
  in
  { create; by_email; by_id; update }
