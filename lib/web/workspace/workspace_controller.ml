(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = User_id.t Authentication.policy

let endpoints ~(auth : authentication)
    ~(find_user : User_id.t -> Account.t option App_effect.t)
    (service : Workspace_service.t) =
  let me actor () =
    let open App_effect.Syntax in
    let* view = Workspace_service.me service ~actor in
    let* user = find_user actor in
    match user with
    | None -> App_effect.fail (App_error.Not_found "user")
    | Some user ->
        App_effect.return
          (Workspace_dto.me_of ~user_id:actor
             ~username:(Username.to_string user.Account.username)
             ~email:(Email.to_string user.Account.email)
             view)
  in
  let create_team actor (body : Workspace_dto.create_team_input) =
    Workspace_service.create_team service ~actor body.slug body.name
  in
  let list_teams actor () = Workspace_service.list_teams service ~actor in
  let get_team id actor () = Workspace_service.get_team service ~actor id in
  let update_team id actor (body : Workspace_dto.update_team_input) =
    Workspace_service.update_team service ~actor id body.name
  in
  let delete_team id actor () = Workspace_service.delete_team service ~actor id in
  let list_team_members id actor () =
    Workspace_service.list_team_members service ~actor id
  in
  let list_team_users id actor () =
    Workspace_service.list_team_users service ~actor id
  in
  let upsert_team_member id user actor (body : Workspace_dto.member_input) =
    let open App_effect.Syntax in
    let* () = Workspace_service.upsert_team_member service ~actor id user body.role in
    Workspace_service.list_team_members service ~actor id
  in
  let remove_team_member id user actor () =
    Workspace_service.remove_team_member service ~actor id user
  in
  let create_project id actor (body : Workspace_dto.create_project_input) =
    Workspace_service.create_project service ~actor id body.slug body.name
      body.description
  in
  let list_team_projects id actor () =
    Workspace_service.list_team_projects service ~actor id
  in
  let list_projects actor () = Workspace_service.list_projects service ~actor in
  let get_project id actor () = Workspace_service.get_project service ~actor id in
  let update_project id actor (body : Workspace_dto.update_project_input) =
    Workspace_service.update_project service ~actor id body.name body.description
  in
  let delete_project id actor () = Workspace_service.delete_project service ~actor id in
  let list_project_members id actor () =
    Workspace_service.list_project_members service ~actor id
  in
  let list_project_users id actor () =
    Workspace_service.list_project_users service ~actor id
  in
  let upsert_project_member id user actor (body : Workspace_dto.member_input) =
    let open App_effect.Syntax in
    let* () =
      Workspace_service.upsert_project_member service ~actor id user body.role
    in
    Workspace_service.list_project_members service ~actor id
  in
  let remove_project_member id user actor () =
    Workspace_service.remove_project_member service ~actor id user
  in
  let list_project_tags id actor () =
    Workspace_service.list_project_tags service ~actor id
  in
  let upsert_project_tag id tag actor body =
    Workspace_service.upsert_project_tag service ~actor id tag body
  in
  let delete_project_tag id tag actor () =
    Workspace_service.delete_project_tag service ~actor id tag
  in
  [
    Endpoint.implement ~auth (Workspace_api.get_me ()) me;
    Endpoint.implement ~auth (Workspace_api.list_teams ()) list_teams;
    Endpoint.implement ~auth (Workspace_api.create_team ()) create_team;
    Endpoint.implement ~auth (Workspace_api.get_team ()) get_team;
    Endpoint.implement ~auth (Workspace_api.update_team ()) update_team;
    Endpoint.implement ~auth (Workspace_api.delete_team ()) delete_team;
    Endpoint.implement ~auth (Workspace_api.list_team_members ()) list_team_members;
    Endpoint.implement ~auth (Workspace_api.list_team_users ()) list_team_users;
    Endpoint.implement ~auth (Workspace_api.upsert_team_member ()) upsert_team_member;
    Endpoint.implement ~auth (Workspace_api.remove_team_member ()) remove_team_member;
    Endpoint.implement ~auth (Workspace_api.list_team_projects ()) list_team_projects;
    Endpoint.implement ~auth (Workspace_api.create_project ()) create_project;
    Endpoint.implement ~auth (Workspace_api.list_projects ()) list_projects;
    Endpoint.implement ~auth (Workspace_api.get_project ()) get_project;
    Endpoint.implement ~auth (Workspace_api.update_project ()) update_project;
    Endpoint.implement ~auth (Workspace_api.delete_project ()) delete_project;
    Endpoint.implement ~auth
      (Workspace_api.list_project_members ())
      list_project_members;
    Endpoint.implement ~auth (Workspace_api.list_project_users ()) list_project_users;
    Endpoint.implement ~auth
      (Workspace_api.upsert_project_member ())
      upsert_project_member;
    Endpoint.implement ~auth
      (Workspace_api.remove_project_member ())
      remove_project_member;
    Endpoint.implement ~auth (Workspace_api.list_project_tags ()) list_project_tags;
    Endpoint.implement ~auth (Workspace_api.upsert_project_tag ()) upsert_project_tag;
    Endpoint.implement ~auth (Workspace_api.delete_project_tag ()) delete_project_tag;
  ]
