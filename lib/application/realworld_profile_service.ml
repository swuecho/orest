open Lwt.Syntax

module Support = Realworld_service_support

type t =
  { get : viewer_id:User_id.t option -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
    follow : follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
    unfollow : follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t }

let create (repository : Realworld_repository.profiles) =
  let get ~viewer_id username =
    let* found = Support.repository (repository.get ~viewer_id username) in
    Lwt.return (Result.bind found (Support.require "profile"))
  in
  let follow ~follower_id username =
    let* target = get ~viewer_id:(Some follower_id) username in
    Support.bind_lwt target (fun target ->
      if User_id.equal target.id follower_id then
        Lwt.return (Error (App_error.invalid "profile" "can't follow yourself"))
      else
        let* followed =
          Support.repository (repository.follow ~follower_id username)
        in
        Support.bind_lwt followed (fun () ->
          get ~viewer_id:(Some follower_id) username))
  in
  let unfollow ~follower_id username =
    let* unfollowed =
      Support.repository (repository.unfollow ~follower_id username)
    in
    Support.bind_lwt unfollowed (fun () ->
      get ~viewer_id:(Some follower_id) username)
  in
  { get; follow; unfollow }
