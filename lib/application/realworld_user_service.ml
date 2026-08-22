open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { register : Realworld_user_validation.registration -> (Realworld.user * string, App_error.t) result Lwt.t;
    login : Realworld_user_validation.credentials -> (Realworld.user * string, App_error.t) result Lwt.t;
    authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
    update : User_id.t -> Realworld_user_validation.update -> (Realworld.user * string, App_error.t) result Lwt.t }

let create ~secret ~(users : Realworld_repository.users)
    ~(profiles : Realworld_repository.profiles) =
  let token (user : Realworld.user) =
    Security.issue_token ~secret (User_id.to_int64 user.id)
  in
  let authenticate encoded =
    match Security.verify_token ~secret encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id ->
        let* found =
          Support.repository (users.by_id (User_id.of_int64 id))
        in
        Lwt.return (Result.bind found (Support.require "user"))
  in
  let register (registration : Realworld_user_validation.registration) =
    let* email_owner = Support.repository (users.by_email registration.email) in
    Support.bind_lwt email_owner (function
      | Some _ -> Lwt.return (Error (App_error.Conflict "email"))
      | None ->
          let* username_owner =
            Support.repository
              (profiles.get ~viewer_id:None registration.username)
          in
          Support.bind_lwt username_owner (function
            | Some _ -> Lwt.return (Error (App_error.Conflict "username"))
            | None ->
                let password_hash =
                  Security.hash_password registration.password |> Password_hash.of_string
                in
                let* created =
                  Support.repository
                    (users.create ~email:registration.email
                       ~username:registration.username ~password_hash)
                in
                Lwt.return (Result.map (fun user -> user, token user) created)))
  in
  let login (credentials : Realworld_user_validation.credentials) =
    let* found = Support.repository (users.by_email credentials.email) in
    Support.bind_lwt found (function
      | Some record when
          Security.verify_password ~password:credentials.password
            (Password_hash.to_string record.password_hash) ->
          Lwt.return (Ok (record.user, token record.user))
      | _ -> Lwt.return (Error App_error.Invalid_credentials))
  in
  let update id (command : Realworld_user_validation.update) =
    let* email_owner =
      match command.email with
      | None -> Lwt.return (Ok None)
      | Some email -> Support.repository (users.by_email email)
    in
    Support.bind_lwt email_owner (function
      | Some record when not (User_id.equal record.user.id id) ->
          Lwt.return (Error (App_error.Conflict "email"))
      | _ ->
          let* username_owner =
            match command.username with
            | None -> Lwt.return (Ok None)
            | Some username ->
                Support.repository (profiles.get ~viewer_id:None username)
          in
          Support.bind_lwt username_owner (function
            | Some profile when not (User_id.equal profile.id id) ->
                Lwt.return (Error (App_error.Conflict "username"))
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
                let* updated = Support.repository (users.update id update) in
                Lwt.return
                  (Result.bind updated (Support.require "user")
                   |> Result.map (fun user -> user, token user))))
  in
  { register; login; authenticate; update }
