(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = User_id.t Authentication.policy

type services = {
  service : Workspace_service.t;
  find_user : User_id.t -> Account.t option App_effect.t;
}

let validate_tag (request : Workspace_dto.tag_request) =
  let open Validation.Syntax in
  let+ display_name =
    Workspace_dto.validate_optional_text "displayName" request.display_name
  and+ color = Workspace_dto.validate_optional_text "color" request.color in
  ({
     display_name;
     color;
     protected = Option.value request.protected ~default:false;
     position = Option.value request.position ~default:0;
   }
    : Workspace_service.tag_input)

let me_of ~user_id ~username ~email (view : Workspace_service.me) : Workspace_dto.me =
  {
    id = User_id.to_int64 user_id;
    username;
    email;
    teams =
      List.map
        (fun (entry : Workspace_service.team_view) ->
          ({
             id = Team_id.to_int64 entry.team.id;
             slug = Team_slug.to_string entry.team.slug;
             name = entry.team.name;
             role = Team_role.to_string entry.role;
           }
            : Workspace_dto.me_team))
        view.teams;
    projects =
      List.map
        (fun (entry : Workspace_service.project_view) ->
          ({
             id = Project_id.to_int64 entry.project.id;
             team_id = Team_id.to_int64 entry.project.team_id;
             slug = Project_slug.to_string entry.project.slug;
             name = entry.project.name;
             role = Option.map Team_role.to_string entry.role;
           }
            : Workspace_dto.me_project))
        view.projects;
  }

let endpoints () : (authentication, services) Endpoint.deferred list =
  let me { service; find_user } actor () =
    let open App_effect.Syntax in
    let* view = Workspace_service.me service ~actor in
    let* user = find_user actor in
    match user with
    | None -> App_effect.fail (App_error.Not_found "user")
    | Some user ->
        App_effect.return
          (me_of ~user_id:actor
             ~username:(Username.to_string user.Account.username)
             ~email:(Email.to_string user.Account.email)
             view)
  in
  let create_team { service; _ } actor (body : Workspace_dto.create_team_input) =
    Workspace_service.create_team service ~actor body.slug body.name
  in
  let list_teams { service; _ } actor () =
    Workspace_service.list_teams service ~actor
  in
  let get_team { service; _ } id actor () =
    Workspace_service.get_team service ~actor id
  in
  let update_team { service; _ } id actor (body : Workspace_dto.update_team_input) =
    Workspace_service.update_team service ~actor id body.name
  in
  let delete_team { service; _ } id actor () =
    Workspace_service.delete_team service ~actor id
  in
  let list_team_members { service; _ } id actor () =
    Workspace_service.list_team_members service ~actor id
  in
  let list_team_users { service; _ } id actor () =
    Workspace_service.list_team_users service ~actor id
  in
  let upsert_team_member { service; _ } id user actor
      (body : Workspace_dto.member_input) =
    let open App_effect.Syntax in
    let* () = Workspace_service.upsert_team_member service ~actor id user body.role in
    Workspace_service.list_team_members service ~actor id
  in
  let remove_team_member { service; _ } id user actor () =
    Workspace_service.remove_team_member service ~actor id user
  in
  let create_project { service; _ } id actor (body : Workspace_dto.create_project_input)
      =
    Workspace_service.create_project service ~actor id body.slug body.name
      body.description
  in
  let list_team_projects { service; _ } id actor () =
    Workspace_service.list_team_projects service ~actor id
  in
  let list_projects { service; _ } actor () =
    Workspace_service.list_projects service ~actor
  in
  let get_project { service; _ } id actor () =
    Workspace_service.get_project service ~actor id
  in
  let update_project { service; _ } id actor (body : Workspace_dto.update_project_input)
      =
    Workspace_service.update_project service ~actor id body.name body.description
  in
  let delete_project { service; _ } id actor () =
    Workspace_service.delete_project service ~actor id
  in
  let list_project_members { service; _ } id actor () =
    Workspace_service.list_project_members service ~actor id
  in
  let list_project_users { service; _ } id actor () =
    Workspace_service.list_project_users service ~actor id
  in
  let upsert_project_member { service; _ } id user actor
      (body : Workspace_dto.member_input) =
    let open App_effect.Syntax in
    let* () =
      Workspace_service.upsert_project_member service ~actor id user body.role
    in
    Workspace_service.list_project_members service ~actor id
  in
  let remove_project_member { service; _ } id user actor () =
    Workspace_service.remove_project_member service ~actor id user
  in
  let list_project_tags { service; _ } id actor () =
    Workspace_service.list_project_tags service ~actor id
  in
  let upsert_project_tag { service; _ } id tag actor body =
    Workspace_service.upsert_project_tag service ~actor id tag body
  in
  let delete_project_tag { service; _ } id tag actor () =
    Workspace_service.delete_project_tag service ~actor id tag
  in
  [
    Endpoint.defer ~auth:Fun.id (Workspace_api.get_me ()) me;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_teams ()) list_teams;
    Endpoint.defer ~auth:Fun.id (Workspace_api.create_team ()) create_team;
    Endpoint.defer ~auth:Fun.id (Workspace_api.get_team ()) get_team;
    Endpoint.defer ~auth:Fun.id (Workspace_api.update_team ()) update_team;
    Endpoint.defer ~auth:Fun.id (Workspace_api.delete_team ()) delete_team;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_team_members ()) list_team_members;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_team_users ()) list_team_users;
    Endpoint.defer ~auth:Fun.id (Workspace_api.upsert_team_member ()) upsert_team_member;
    Endpoint.defer ~auth:Fun.id (Workspace_api.remove_team_member ()) remove_team_member;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_team_projects ()) list_team_projects;
    Endpoint.defer ~auth:Fun.id (Workspace_api.create_project ()) create_project;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_projects ()) list_projects;
    Endpoint.defer ~auth:Fun.id (Workspace_api.get_project ()) get_project;
    Endpoint.defer ~auth:Fun.id (Workspace_api.update_project ()) update_project;
    Endpoint.defer ~auth:Fun.id (Workspace_api.delete_project ()) delete_project;
    Endpoint.defer ~auth:Fun.id
      (Workspace_api.list_project_members ())
      list_project_members;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_project_users ()) list_project_users;
    Endpoint.defer ~auth:Fun.id
      (Workspace_api.upsert_project_member ())
      upsert_project_member;
    Endpoint.defer ~auth:Fun.id
      (Workspace_api.remove_project_member ())
      remove_project_member;
    Endpoint.defer ~auth:Fun.id (Workspace_api.list_project_tags ()) list_project_tags;
    Endpoint.defer ~auth:Fun.id
      (Workspace_api.upsert_project_tag () |> Spec.validate_body validate_tag)
      upsert_project_tag;
    Endpoint.defer ~auth:Fun.id (Workspace_api.delete_project_tag ()) delete_project_tag;
  ]
