open App_effect.Syntax

type t = {
  register : Account_input.registration -> (Account.t * string) App_effect.t;
  login : Account_input.credentials -> (Account.t * string) App_effect.t;
  authenticate : string -> Account.t App_effect.t;
  update : User_id.t -> Account_input.update -> (Account.t * string) App_effect.t;
}

let create ~(tokens : Token_service.t) ~(password_hasher : Password_hasher.t)
    ~(accounts : Account_port.t) =
  let token (account : Account.t) = tokens.issue account.id in
  let authenticate encoded =
    match tokens.verify encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id -> accounts.by_id id |> Application_result.required ~resource:"account"
  in
  let register (registration : Account_input.registration) =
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
            App_effect.return (created, token created))
  in
  let login (credentials : Account_input.credentials) =
    let* found = accounts.by_email credentials.email in
    match found with
    | Some record
      when password_hasher.verify ~password:credentials.password record.password_hash ->
        App_effect.return (record.user, token record.user)
    | _ -> App_effect.fail App_error.Invalid_credentials
  in
  let update id (command : Account_input.update) =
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
              accounts.update id update
              |> Application_result.required ~resource:"account"
            in
            App_effect.return (account, token account))
  in
  { register; login; authenticate; update }
