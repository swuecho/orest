open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { register : Realworld_user_validation.registration -> (Realworld.user * string, App_error.t) result Lwt.t;
    login : Realworld_user_validation.credentials -> (Realworld.user * string, App_error.t) result Lwt.t;
    authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
    update : int64 -> Realworld_user_validation.update -> (Realworld.user * string, App_error.t) result Lwt.t }

let create ~secret ~(users : Realworld_repository.users)
    ~(profiles : Realworld_repository.profiles) =
  let token (user : Realworld.user) = Security.issue_token ~secret user.id in
  let authenticate encoded =
    match Security.verify_token ~secret encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id ->
        let* found = users.by_id id in
        Lwt.return (Result.bind found (Support.require "user"))
  in
  let register (registration : Realworld_user_validation.registration) =
    let* email_owner = users.by_email registration.email in
    Support.bind_lwt email_owner (function
      | Some _ -> Lwt.return (Error (App_error.Conflict "email"))
      | None ->
          let* username_owner = profiles.get ~viewer_id:None registration.username in
          Support.bind_lwt username_owner (function
            | Some _ -> Lwt.return (Error (App_error.Conflict "username"))
            | None ->
                let password_hash = Security.hash_password registration.password in
                let* created =
                  users.create ~email:registration.email ~username:registration.username
                    ~password_hash
                in
                Lwt.return (Result.map (fun user -> user, token user) created)))
  in
  let login (credentials : Realworld_user_validation.credentials) =
    let* found = users.by_email credentials.email in
    Support.bind_lwt found (function
      | Some user when Security.verify_password ~password:credentials.password user.password_hash ->
          Lwt.return (Ok (user, token user))
      | _ -> Lwt.return (Error App_error.Invalid_credentials))
  in
  let update id (command : Realworld_user_validation.update) =
    let* email_owner =
      match command.email with
      | None -> Lwt.return (Ok None)
      | Some email -> users.by_email email
    in
    Support.bind_lwt email_owner (function
      | Some user when user.id <> id ->
          Lwt.return (Error (App_error.Conflict "email"))
      | _ ->
          let* username_owner =
            match command.username with
            | None -> Lwt.return (Ok None)
            | Some username -> profiles.get ~viewer_id:None username
          in
          Support.bind_lwt username_owner (function
            | Some profile when profile.id <> id ->
                Lwt.return (Error (App_error.Conflict "username"))
            | _ ->
                let update : Realworld.user_update =
                  { email = command.email;
                    username = command.username;
                    password_hash = Option.map Security.hash_password command.password;
                    bio = command.bio;
                    image = command.image }
                in
                let* updated = users.update id update in
                Lwt.return
                  (Result.bind updated (Support.require "user")
                   |> Result.map (fun user -> user, token user))))
  in
  { register; login; authenticate; update }
