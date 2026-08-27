open Lwt_result.Syntax

type t = {
  get :
    viewer_id:User_id.t option ->
    Username.t ->
    (Realworld_profile_view.t, App_error.t) result Lwt.t;
  follow :
    follower_id:User_id.t ->
    Username.t ->
    (Realworld_profile_view.t, App_error.t) result Lwt.t;
  unfollow :
    follower_id:User_id.t ->
    Username.t ->
    (Realworld_profile_view.t, App_error.t) result Lwt.t;
}

let create (repository : Realworld_profile_port.t) =
  let get ~viewer_id username =
    repository.get ~viewer_id username
    |> Application_result.required ~resource:"profile"
  in
  let follow ~follower_id username =
    let* target = get ~viewer_id:(Some follower_id) username in
    if User_id.equal target.profile.id follower_id then
      Lwt_result.fail (App_error.invalid "profile" "can't follow yourself")
    else
      let* () = repository.follow ~follower_id username in
      get ~viewer_id:(Some follower_id) username
  in
  let unfollow ~follower_id username =
    let* () = repository.unfollow ~follower_id username in
    get ~viewer_id:(Some follower_id) username
  in
  { get; follow; unfollow }
