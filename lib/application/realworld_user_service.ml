open Lwt_result.Syntax

type t =
  { register : Realworld_user_validation.registration -> (Realworld.user * string, App_error.t) result Lwt.t;
    login : Realworld_user_validation.credentials -> (Realworld.user * string, App_error.t) result Lwt.t;
    authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
    update : User_id.t -> Realworld_user_validation.update -> (Realworld.user * string, App_error.t) result Lwt.t }

let create ~now ~secret ~(users : Realworld_user_port.t)
    ~(profiles : Realworld_profile_port.t) =
  let token (user : Realworld.user) =
    Security.issue_token ~now:(now ()) ~secret (User_id.to_int64 user.id)
  in
  let authenticate encoded =
    match Security.verify_token ~now:(now ()) ~secret encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id ->
        users.by_id (User_id.of_int64 id)
        |> Application_result.required ~resource:"user"
  in
  let register (registration : Realworld_user_validation.registration) =
    let* email_owner = users.by_email registration.email in
    match email_owner with
      | Some _ -> Lwt_result.fail (App_error.Conflict "email")
      | None ->
          let* username_owner =
            profiles.get ~viewer_id:None registration.username
          in
          (match username_owner with
            | Some _ -> Lwt_result.fail (App_error.Conflict "username")
            | None ->
                let password_hash =
                  Security.hash_password registration.password |> Password_hash.of_string
                in
                let* created =
                  users.create ~email:registration.email
                    ~username:registration.username ~password_hash
                in
                Lwt_result.return (created, token created))
  in
  let login (credentials : Realworld_user_validation.credentials) =
    let* found = users.by_email credentials.email in
    (match found with
      | Some record when
          Security.verify_password ~password:credentials.password
            (Password_hash.to_string record.password_hash) ->
          let encoded = Password_hash.to_string record.password_hash in
          let* user =
            if Security.password_needs_rehash encoded then
              let update : Realworld.user_update =
                { email = None; username = None;
                  password_hash =
                    Some
                      (Security.hash_password credentials.password
                       |> Password_hash.of_string);
                  bio = None; image = None }
              in
              users.update record.user.id update
              |> Application_result.required ~resource:"user"
            else Lwt_result.return record.user
          in
          Lwt_result.return (user, token user)
      | _ -> Lwt_result.fail App_error.Invalid_credentials)
  in
  let update id (command : Realworld_user_validation.update) =
    let* email_owner =
      match command.email with
      | None -> Lwt_result.return None
      | Some email -> users.by_email email
    in
    (match email_owner with
      | Some record when not (User_id.equal record.user.id id) ->
          Lwt_result.fail (App_error.Conflict "email")
      | _ ->
          let* username_owner =
            match command.username with
            | None -> Lwt_result.return None
            | Some username ->
                profiles.get ~viewer_id:None username
          in
          (match username_owner with
            | Some profile when not (User_id.equal profile.id id) ->
                Lwt_result.fail (App_error.Conflict "username")
            | _ ->
                let update : Realworld.user_update =
                  { email = command.email;
                    username = command.username;
                    password_hash =
                      Option.map
                        (fun password ->
                          Security.hash_password password |> Password_hash.of_string)
                        command.password;
                    bio = command.bio;
                    image = command.image }
                in
                let* user =
                  users.update id update
                  |> Application_result.required ~resource:"user"
                in
                Lwt_result.return (user, token user)))
  in
  { register; login; authenticate; update }
