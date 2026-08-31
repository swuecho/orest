let unavailable () =
  App_effect.fail
    (App_error.infrastructure_failure ~component:"openapi-export"
       ~operation:"unreachable" ~kind:App_error.Unavailable
       ~diagnostic:"contract-only service was invoked")

let endpoints ~server_url =
  let todos : Todo_repository.t =
    {
      list = unavailable;
      find = (fun _ -> unavailable ());
      create = (fun _ -> unavailable ());
      patch = (fun _ _ -> unavailable ());
      delete = (fun _ -> unavailable ());
      delete_all = unavailable;
    }
  in
  let users : Realworld_user_port.t =
    {
      create = (fun ~email:_ ~username:_ ~password_hash:_ -> unavailable ());
      by_email = (fun _ -> unavailable ());
      by_id = (fun _ -> unavailable ());
      update = (fun _ _ -> unavailable ());
    }
  in
  let profiles : Realworld_profile_port.t =
    {
      get = (fun ~viewer_id:_ _ -> unavailable ());
      follow = (fun ~follower_id:_ _ -> unavailable ());
      unfollow = (fun ~follower_id:_ _ -> unavailable ());
    }
  in
  let articles : Realworld_article_port.t =
    {
      create = (fun ~author_id:_ ~slug:_ _ -> unavailable ());
      get = (fun ~viewer_id:_ _ -> unavailable ());
      list = (fun ~viewer_id:_ _ -> unavailable ());
      feed = (fun ~viewer_id:_ _ -> unavailable ());
      update = (fun ~author_id:_ ~slug:_ ~new_slug:_ _ -> unavailable ());
      delete = (fun ~author_id:_ ~slug:_ -> unavailable ());
      favorite = (fun ~user_id:_ ~slug:_ -> unavailable ());
      unfavorite = (fun ~user_id:_ ~slug:_ -> unavailable ());
    }
  in
  let comments : Realworld_comment_port.t =
    {
      create = (fun ~author_id:_ ~slug:_ ~body:_ -> unavailable ());
      get = (fun ~viewer_id:_ _ -> unavailable ());
      list = (fun ~viewer_id:_ ~slug:_ -> unavailable ());
      delete = (fun ~author_id:_ ~id:_ -> unavailable ());
    }
  in
  let tags : Realworld_tag_port.t = { list = unavailable } in
  let tokens = Token_service.create ~issue:(fun _ -> "token") ~verify:(fun _ -> None) in
  let password_hasher =
    Password_hasher.create
      ~hash:(fun value -> Password_hash.of_string (New_password.to_string value))
      ~verify:(fun ~password:_ _ -> false)
  in
  let user_service =
    Realworld_user_service.create ~tokens ~password_hasher ~users ~profiles
  in
  let article_service =
    Realworld_article_service.create
      ~randomness:
        (Runtime.Randomness.create ~bytes:(fun count -> String.make count '\000'))
      articles
  in
  let realworld =
    Realworld_controller.endpoints ~users:user_service
      ~profiles:(Realworld_profile_service.create profiles)
      ~articles:article_service
      ~comments:(Realworld_comment_service.create ~find_article:articles.get ~comments)
      ~tags:(Realworld_tag_service.create tags)
  in
  let todo =
    Todo_controller.endpoints ~service:(Todo_service.create todos)
      ~public_todos_url:(server_url ^ "/todos")
  in
  let health = Health_controller.endpoints ~readiness:(fun () -> unavailable ()) in
  health @ todo @ realworld

let () =
  let output = ref "openapi.json" in
  let server_url = ref "http://localhost:8080" in
  let options =
    [
      ("--output", Arg.Set_string output, "Output JSON file (default: openapi.json)");
      ( "--server-url",
        Arg.Set_string server_url,
        "Base URL included in the OpenAPI servers array" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "export_openapi [--output FILE] [--server-url URL]";
  let document =
    endpoints ~server_url:!server_url
    |> Endpoint.contracts
    |> Openapi_document.json ~servers:[ !server_url ]
  in
  let channel = open_out !output in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> Yojson.Safe.pretty_to_channel channel document)
