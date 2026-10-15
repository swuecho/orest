open App_effect.Syntax

type t = {
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  accounts : Account_port.t;
}

let token { tokens; _ } (account : Account.t) = tokens.issue account.id

let authenticate { tokens; accounts; _ } encoded =
  match tokens.verify encoded with
  | None -> Lwt.return (Error App_error.Unauthorized)
  | Some id -> accounts.by_id id |> Application_result.required ~resource:"account"

let register ({ password_hasher; accounts; _ } as service)
    (registration : Account_input.registration) =
  let* email_owner = accounts.by_email registration.email in
  match email_owner with
  | Some _ -> App_effect.fail (App_error.Conflict "email")
  | None -> (
      let* username_owner = accounts.by_username registration.username in
      match username_owner with
      | Some _ -> App_effect.fail (App_error.Conflict "username")
      | None ->
          let password_hash = password_hasher.hash registration.password in
          let* created =
            accounts.create ~email:registration.email ~username:registration.username
              ~password_hash
          in
          App_effect.return (created, token service created))

let login ({ password_hasher; accounts; _ } as service)
    (credentials : Account_input.credentials) =
  let* found = accounts.by_email credentials.email in
  match found with
  | Some record
    when password_hasher.verify ~password:credentials.password record.password_hash ->
      App_effect.return (record.user, token service record.user)
  | _ -> App_effect.fail App_error.Invalid_credentials

let update ({ password_hasher; accounts; _ } as service) id
    (command : Account_input.update) =
  let* email_owner =
    match command.email with
    | None -> App_effect.return None
    | Some email -> accounts.by_email email
  in
  match email_owner with
  | Some record when not (User_id.equal record.user.id id) ->
      App_effect.fail (App_error.Conflict "email")
  | _ -> (
      let* username_owner =
        match command.username with
        | None -> App_effect.return None
        | Some username -> accounts.by_username username
      in
      match username_owner with
      | Some owner when not (User_id.equal owner.id id) ->
          App_effect.fail (App_error.Conflict "username")
      | _ ->
          let update : Account.update =
            {
              email = command.email;
              username = command.username;
              password_hash = Option.map password_hasher.hash command.password;
              bio = command.bio;
              image = command.image;
            }
          in
          let* account =
            accounts.update id update |> Application_result.required ~resource:"account"
          in
          App_effect.return (account, token service account))
