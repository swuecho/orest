let decode_account_row ~operation (row : Queries.create_app_user_row) =
  [%stored_row
    operation
      {
        Account.id = User_id.of_int64 row.id;
        email = row.email [@stored.parse Email.parse];
        username = row.username [@stored.parse Username.parse];
        bio = row.bio;
        image = row.image;
      }]

let decode_updated_account_row (row : Queries.update_app_user_row) =
  [%stored_row
    "update_app_user"
      {
        Account.id = User_id.of_int64 row.user_id;
        email = row.user_email [@stored.parse Email.parse];
        username = row.user_username [@stored.parse Username.parse];
        bio = row.user_bio;
        image = row.user_image;
      }]

let decode_login_row (row : Queries.create_app_user_row) =
  let open Result.Syntax in
  let+ user = decode_account_row ~operation:"find_app_user_by_email" row in
  Account.{ user; password_hash = Password_hash.of_string row.password_hash }

let create (database : Database.t) : Account_port.t =
  let known_conflict =
    Postgres_error.known_conflict
      ~constraints:
        [ ("app_users_email_key", "email"); ("app_users_username_key", "username") ]
  in
  let create ~email ~username ~password_hash =
    Database.execute_one database
      (Queries.create_app_user ~email:(Email.to_string email)
         ~username:(Username.to_string username)
         ~password_hash:(Password_hash.to_string password_hash))
      ~decode:(decode_account_row ~operation:"create_app_user")
    |> App_effect.map_error known_conflict
  in
  let by_email email =
    Database.execute_first database
      (Queries.find_app_user_by_email ~email:(Email.to_string email))
      ~decode:decode_login_row
  in
  let by_username username =
    Database.execute_first database
      (Queries.find_app_user_by_username ~username:(Username.to_string username))
      ~decode:(decode_account_row ~operation:"find_app_user_by_username")
  in
  let by_id id =
    Database.execute_first database
      (Queries.find_app_user_by_id ~id:(User_id.to_int64 id))
      ~decode:(decode_account_row ~operation:"find_app_user_by_id")
  in
  let update id (update : Account.update) =
    Database.execute_first database
      (Queries.update_app_user ~id:(User_id.to_int64 id)
         ~email:(Option.map Email.to_string update.email)
         ~username:(Option.map Username.to_string update.username)
         ~password_hash:(Option.map Password_hash.to_string update.password_hash)
         ~set_bio:(Option.is_some update.bio) ~bio:(Option.join update.bio)
         ~set_image:(Option.is_some update.image) ~image:(Option.join update.image))
      ~decode:decode_updated_account_row
    |> App_effect.map_error known_conflict
  in
  { create; by_email; by_username; by_id; update }
