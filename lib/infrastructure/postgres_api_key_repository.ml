let decode_api_key_row (row : Queries.create_api_key_row) :
    (Api_key.t, App_error.t) result =
  Ok
    {
      id = Api_key_id.of_int64 row.id;
      user_id = User_id.of_int64 row.user_id;
      name = row.name;
      prefix = row.prefix;
      created_at = row.created_at;
      last_used_at = row.last_used_at;
      expires_at = row.expires_at;
      revoked_at = row.revoked_at;
    }

let create (database : Database.t) : Api_key_port.t =
  let create (key : Api_key_port.new_key) =
    Database.execute_one database Queries.CreateApiKey.query
      {
        user_id = User_id.to_int64 key.user_id;
        name = key.name;
        prefix = key.prefix;
        token_hash = key.token_hash;
        expires_at = key.expires_at;
      }
      ~decode:decode_api_key_row
  in
  let list_for_user user_id =
    Database.execute_list database Queries.ListApiKeysForUser.query
      { user_id = User_id.to_int64 user_id }
      ~decode:decode_api_key_row
  in
  let find_active_by_hash token_hash =
    Database.execute_first database Queries.FindActiveApiKeyByHash.query { token_hash }
      ~decode:decode_api_key_row
  in
  let revoke user_id key_id =
    Database.execute_first database Queries.RevokeApiKey.query
      { id = Api_key_id.to_int64 key_id; user_id = User_id.to_int64 user_id }
      ~decode:decode_api_key_row
  in
  let touch_last_used key_id =
    Database.execute database Queries.TouchApiKeyLastUsed.query
      { id = Api_key_id.to_int64 key_id }
  in
  { create; list_for_user; find_active_by_hash; revoke; touch_last_used }
