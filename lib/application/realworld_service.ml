open Lwt.Syntax

type registration = { email : string; username : string; password : string }
type credentials = { email : string; password : string }

type t =
  { register : registration -> (Realworld.user * string, App_error.t) result Lwt.t;
    login : credentials -> (Realworld.user * string, App_error.t) result Lwt.t;
    authenticate : string -> (Realworld.user, App_error.t) result Lwt.t;
    update_user : int64 -> email:string option -> username:string option -> password:string option -> bio:string option option -> image:string option option -> (Realworld.user * string, App_error.t) result Lwt.t;
    profile : viewer_id:int64 option -> string -> (Realworld.profile, App_error.t) result Lwt.t;
    follow : follower_id:int64 -> string -> (Realworld.profile, App_error.t) result Lwt.t;
    unfollow : follower_id:int64 -> string -> (Realworld.profile, App_error.t) result Lwt.t;
    create_article : author_id:int64 -> Realworld.new_article -> (Realworld.article, App_error.t) result Lwt.t;
    article : viewer_id:int64 option -> string -> (Realworld.article, App_error.t) result Lwt.t;
    list_articles : viewer_id:int64 option -> Realworld.article_filters -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    feed : viewer_id:int64 -> limit:int32 -> offset:int32 -> (Realworld.article list * int64, App_error.t) result Lwt.t;
    update_article : user_id:int64 -> slug:string -> Realworld.article_update -> (Realworld.article, App_error.t) result Lwt.t;
    delete_article : user_id:int64 -> slug:string -> (unit, App_error.t) result Lwt.t;
    favorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t;
    unfavorite : user_id:int64 -> slug:string -> (Realworld.article, App_error.t) result Lwt.t;
    create_comment : user_id:int64 -> slug:string -> body:string -> (Realworld.comment, App_error.t) result Lwt.t;
    comments : viewer_id:int64 option -> slug:string -> (Realworld.comment list, App_error.t) result Lwt.t;
    delete_comment : user_id:int64 -> slug:string -> id:int64 -> (unit, App_error.t) result Lwt.t;
    tags : unit -> (string list, App_error.t) result Lwt.t }

let required field value =
  if String.trim value = "" then Error (App_error.Validation (field, "can't be blank"))
  else Ok value

let option_satisfies predicate = function
  | Some value -> predicate value
  | None -> false

let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let bind_lwt result function_ =
  match result with Error error -> Lwt.return (Error error) | Ok value -> function_ value

let create ~secret (repository : Realworld_repository.t) =
  let token (user : Realworld.user) = Security.issue_token ~secret user.id in
  let authenticate encoded =
    match Security.verify_token ~secret encoded with
    | None -> Lwt.return (Error App_error.Unauthorized)
    | Some id ->
        let* found = repository.user_by_id id in
        Lwt.return (Result.bind found (require "user"))
  in
  let profile ~viewer_id username =
    let* found = repository.profile ~viewer_id username in
    Lwt.return (Result.bind found (require "profile"))
  in
  let article ~viewer_id slug =
    let* found = repository.article ~viewer_id slug in
    Lwt.return (Result.bind found (require "article"))
  in
  let register (registration : registration) =
    match required "email" registration.email, required "username" registration.username,
          required "password" registration.password with
    | Error error, _, _ | _, Error error, _ | _, _, Error error -> Lwt.return (Error error)
    | Ok email, Ok username, Ok password ->
        let* email_user = repository.user_by_email email in
        bind_lwt email_user (function
          | Some _ -> Lwt.return (Error (App_error.Conflict "email"))
          | None ->
              let* named = repository.profile ~viewer_id:None username in
              bind_lwt named (function
                | Some _ -> Lwt.return (Error (App_error.Conflict "username"))
                | None ->
                    let password_hash = Security.hash_password password in
                    let* created = repository.create_user ~email ~username ~password_hash in
                    Lwt.return (Result.map (fun user -> user, token user) created)))
  in
  let login credentials =
    match required "email" credentials.email, required "password" credentials.password with
    | Error error, _ | _, Error error -> Lwt.return (Error error)
    | Ok email, Ok password ->
        let* found = repository.user_by_email email in
        bind_lwt found (function
          | Some user when Security.verify_password ~password user.password_hash ->
              Lwt.return (Ok (user, token user))
          | _ -> Lwt.return (Error App_error.Invalid_credentials))
  in
  let update_user id ~email ~username ~password ~bio ~image =
    if Option.is_none email && Option.is_none username && Option.is_none password
       && Option.is_none bio && Option.is_none image then
      Lwt.return (Error (App_error.Validation ("user", "must contain at least one field")))
    else if option_satisfies (fun value -> String.trim value = "") email then
      Lwt.return (Error (App_error.Validation ("email", "can't be blank")))
    else if option_satisfies (fun value -> String.trim value = "") username then
      Lwt.return (Error (App_error.Validation ("username", "can't be blank")))
    else if option_satisfies (fun value -> String.length value < 8) password then
      Lwt.return (Error (App_error.Validation ("password", "is too short (minimum is 8 characters)")))
    else
      let* email_owner =
        match email with
        | None -> Lwt.return (Ok None)
        | Some email -> repository.user_by_email email
      in
      bind_lwt email_owner (function
        | Some user when user.id <> id ->
            Lwt.return (Error (App_error.Conflict "email"))
        | _ ->
            let* username_owner =
              match username with
              | None -> Lwt.return (Ok None)
              | Some username -> repository.profile ~viewer_id:None username
            in
            bind_lwt username_owner (function
              | Some profile when profile.id <> id ->
                  Lwt.return (Error (App_error.Conflict "username"))
              | _ ->
                  let password_hash = Option.map Security.hash_password password in
                  let update : Realworld.user_update =
                    { email; username; password_hash; bio; image }
                  in
                  let* updated = repository.update_user id update in
                  Lwt.return
                    (Result.bind updated (require "user")
                     |> Result.map (fun user -> user, token user))))
  in
  let follow ~follower_id username =
    let* target = profile ~viewer_id:(Some follower_id) username in
    bind_lwt target (fun target ->
      if target.id = follower_id then Lwt.return (Error (App_error.Validation ("profile", "can't follow yourself")))
      else
        let* followed = repository.follow ~follower_id username in
        bind_lwt followed (fun () -> profile ~viewer_id:(Some follower_id) username))
  in
  let unfollow ~follower_id username =
    let* unfollowed = repository.unfollow ~follower_id username in
    bind_lwt unfollowed (fun () -> profile ~viewer_id:(Some follower_id) username)
  in
  let create_article ~author_id (new_article : Realworld.new_article) =
    match required "title" new_article.title,
          required "description" new_article.description,
          required "body" new_article.body with
    | Error error, _, _ | _, Error error, _ | _, _, Error error -> Lwt.return (Error error)
    | Ok _, Ok _, Ok _ ->
        let suffix = Mirage_crypto_rng_unix.getrandom 4 |> Hex.of_string |> Hex.show in
        let slug = Security.slugify new_article.title ^ "-" ^ suffix in
        let* created = repository.create_article ~author_id ~slug new_article in
        bind_lwt created (fun _ -> article ~viewer_id:(Some author_id) slug)
  in
  let update_article ~user_id ~slug (update : Realworld.article_update) =
    let* existing = article ~viewer_id:(Some user_id) slug in
    bind_lwt existing (fun existing ->
      if existing.author.id <> user_id then Lwt.return (Error (App_error.Forbidden "article"))
      else
        let new_slug = Option.map Security.slugify update.Realworld.title in
        let* updated = repository.update_article ~author_id:user_id ~slug ~new_slug update in
        bind_lwt updated (function
          | None -> Lwt.return (Error (App_error.Not_found "article"))
          | Some current_slug ->
              let* tags =
                match update.tag_list with
                | None -> Lwt.return (Ok ())
                | Some tags -> repository.replace_tags ~article_id:existing.id tags
              in
              bind_lwt tags (fun () -> article ~viewer_id:(Some user_id) current_slug)))
  in
  let delete_article ~user_id ~slug =
    let* existing = article ~viewer_id:(Some user_id) slug in
    bind_lwt existing (fun existing ->
      if existing.author.id <> user_id then Lwt.return (Error (App_error.Forbidden "article"))
      else repository.delete_article ~author_id:user_id ~slug)
  in
  let favorite ~user_id ~slug =
    let* existing = article ~viewer_id:(Some user_id) slug in
    bind_lwt existing (fun _ ->
      let* result = repository.favorite ~user_id ~slug in
      bind_lwt result (fun () -> article ~viewer_id:(Some user_id) slug))
  in
  let unfavorite ~user_id ~slug =
    let* existing = article ~viewer_id:(Some user_id) slug in
    bind_lwt existing (fun _ ->
      let* result = repository.unfavorite ~user_id ~slug in
      bind_lwt result (fun () -> article ~viewer_id:(Some user_id) slug))
  in
  let create_comment ~user_id ~slug ~body =
    match required "body" body with
    | Error error -> Lwt.return (Error error)
    | Ok body ->
        let* existing = article ~viewer_id:(Some user_id) slug in
        bind_lwt existing (fun _ ->
          let* created = repository.create_comment ~author_id:user_id ~slug ~body in
          bind_lwt created (fun id ->
            let* found = repository.comment ~viewer_id:(Some user_id) id in
            Lwt.return (Result.bind found (require "comment"))))
  in
  let comments ~viewer_id ~slug =
    let* existing = article ~viewer_id slug in
    bind_lwt existing (fun _ -> repository.comments ~viewer_id ~slug)
  in
  let delete_comment ~user_id ~slug ~id =
    let* existing_article = article ~viewer_id:(Some user_id) slug in
    bind_lwt existing_article (fun existing_article ->
      let* found = repository.comment ~viewer_id:(Some user_id) id in
      bind_lwt found (function
        | None -> Lwt.return (Error (App_error.Not_found "comment"))
        | Some comment when comment.article_id <> existing_article.id ->
            Lwt.return (Error (App_error.Not_found "comment"))
        | Some comment when comment.author_id <> user_id ->
            Lwt.return (Error (App_error.Forbidden "comment"))
        | Some _ -> repository.delete_comment ~author_id:user_id ~id))
  in
  { register; login; authenticate; update_user; profile; follow; unfollow;
    create_article; article; list_articles = repository.list_articles; feed = repository.feed;
    update_article; delete_article; favorite; unfavorite; create_comment; comments;
    delete_comment; tags = repository.tags }
