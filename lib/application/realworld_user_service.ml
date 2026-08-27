open Lwt_result.Syntax

type t = {
  register :
    Realworld_user_input.registration ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  login :
    Realworld_user_input.credentials ->
    (Realworld.user * string, App_error.t) result Lwt.t;
  authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
  update :
    User_id.t ->
    Realworld_user_input.update ->
    (Realworld.user * string, App_error.t) result Lwt.t;
}

let create ~(tokens : Token_service.t) ~(password_hasher : Password_hasher.t)
    ~(users : Realworld_user_port.t) ~(profiles : Realworld_profile_port.t) =
  let token (user : Realworld.user) = tokens.issue user.id in
  let authenticate encoded =
    match tokens.verify encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id -> users.by_id id |> Application_result.required ~resource:"user"
  in
  let register (registration : Realworld_user_input.registration) =
    let* email_owner = users.by_email registration.email in
    match email_owner with
    | Some _ -> Lwt_result.fail (App_error.Conflict "email")
    | None -> (
        let* username_owner = profiles.get ~viewer_id:None registration.username in
        match username_owner with
        | Some _ -> Lwt_result.fail (App_error.Conflict "username")
        | None ->
            let password_hash = password_hasher.hash registration.password in
            let* created =
              users.create ~email:registration.email ~username:registration.username
                ~password_hash
            in
            Lwt_result.return (created, token created))
  in
  let login (credentials : Realworld_user_input.credentials) =
    let* found = users.by_email credentials.email in
    match found with
    | Some record
      when password_hasher.verify ~password:credentials.password record.password_hash ->
        Lwt_result.return (record.user, token record.user)
    | _ -> Lwt_result.fail App_error.Invalid_credentials
  in
  let update id (command : Realworld_user_input.update) =
    let* email_owner =
      match command.email with
      | None -> Lwt_result.return None
      | Some email -> users.by_email email
    in
    match email_owner with
    | Some record when not (User_id.equal record.user.id id) ->
        Lwt_result.fail (App_error.Conflict "email")
    | _ -> (
        let* username_owner =
          match command.username with
          | None -> Lwt_result.return None
          | Some username -> profiles.get ~viewer_id:None username
        in
        match username_owner with
        | Some profile when not (User_id.equal profile.profile.id id) ->
            Lwt_result.fail (App_error.Conflict "username")
        | _ ->
            let update : Realworld.user_update =
              {
                email = command.email;
                username = command.username;
                password_hash = Option.map password_hasher.hash command.password;
                bio = command.bio;
                image = command.image;
              }
            in
            let* user =
              users.update id update |> Application_result.required ~resource:"user"
            in
            Lwt_result.return (user, token user))
  in
  { register; login; authenticate; update }
