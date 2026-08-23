open Lwt_result.Syntax

module Result = Application_result

type t =
  { get : viewer_id:User_id.t option -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
    follow : follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t;
    unfollow : follower_id:User_id.t -> Username.t -> (Realworld.profile, App_error.t) result Lwt.t }

let create (repository : Realworld_repository.profiles) =
  let get ~viewer_id username =
    let* found = Result.repository (repository.get ~viewer_id username) in
    Lwt.return (Result.require "profile" found)
  in
  let follow ~follower_id username =
    let* target = get ~viewer_id:(Some follower_id) username in
    if User_id.equal target.id follower_id then
      Lwt_result.fail (App_error.invalid "profile" "can't follow yourself")
    else
      let* () = Result.repository (repository.follow ~follower_id username) in
      get ~viewer_id:(Some follower_id) username
  in
  let unfollow ~follower_id username =
    let* () =
      Result.repository (repository.unfollow ~follower_id username)
    in
    get ~viewer_id:(Some follower_id) username
  in
  { get; follow; unfollow }
