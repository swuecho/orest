(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = User_id.t Authentication.policy

let team_id =
  Route.param ~name:"team" ~description:"Team identifier"
    Scalar_codec.(map Team_id.of_int64 (brand ~component:"TeamId" id))

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Scalar_codec.(map Project_id.of_int64 (brand ~component:"ProjectId" id))

let member_id =
  Route.param ~name:"user" ~description:"User identifier"
    Scalar_codec.(map User_id.of_int64 (brand ~component:"UserId" id))

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Scalar_codec.(refine Tag_name.parse string)

(* Name the two shared resource prefixes once, so routes under them omit the repeated
   collection and identifier segments and their handlers take the id first. A prefix is
   a function, not a value; {!Route.scope} documents why. *)
let team route = Route.scope Route.(root / "api" / "teams" /: team_id) route
let project route = Route.scope Route.(root / "api" / "projects" /: project_id) route

let endpoints ~(auth : authentication)
    ~(find_user : User_id.t -> Account.t option App_effect.t)
    (service : Workspace_service.t) =
  let tags = [ "Workspace" ] in
  let me actor _ =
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
  let create_team actor (body : Workspace_dto.create_team_input) _ =
    Workspace_service.create_team service ~actor body.slug body.name
  in
  let list_teams actor _ = Workspace_service.list_teams service ~actor in
  let get_team id actor _ = Workspace_service.get_team service ~actor id in
  let update_team id actor (body : Workspace_dto.update_team_input) _ =
    Workspace_service.update_team service ~actor id body.name
  in
  let delete_team id actor _ = Workspace_service.delete_team service ~actor id in
  let list_team_members id actor _ =
    Workspace_service.list_team_members service ~actor id
  in
  let list_team_users id actor _ =
    Workspace_service.list_team_users service ~actor id
  in
  let upsert_team_member id user actor (body : Workspace_dto.member_input) _ =
    let open App_effect.Syntax in
    let* () = Workspace_service.upsert_team_member service ~actor id user body.role in
    Workspace_service.list_team_members service ~actor id
  in
  let remove_team_member id user actor _ =
    Workspace_service.remove_team_member service ~actor id user
  in
  let create_project id actor (body : Workspace_dto.create_project_input) _ =
    Workspace_service.create_project service ~actor id body.slug body.name
      body.description
  in
  let list_team_projects id actor _ =
    Workspace_service.list_team_projects service ~actor id
  in
  let list_projects actor _ = Workspace_service.list_projects service ~actor in
  let get_project id actor _ = Workspace_service.get_project service ~actor id in
  let update_project id actor (body : Workspace_dto.update_project_input) _ =
    Workspace_service.update_project service ~actor id body.name body.description
  in
  let delete_project id actor _ = Workspace_service.delete_project service ~actor id in
  let list_project_members id actor _ =
    Workspace_service.list_project_members service ~actor id
  in
  let list_project_users id actor _ =
    Workspace_service.list_project_users service ~actor id
  in
  let upsert_project_member id user actor (body : Workspace_dto.member_input) _ =
    let open App_effect.Syntax in
    let* () =
      Workspace_service.upsert_project_member service ~actor id user body.role
    in
    Workspace_service.list_project_members service ~actor id
  in
  let remove_project_member id user actor _ =
    Workspace_service.remove_project_member service ~actor id user
  in
  let list_project_tags id actor _ =
    Workspace_service.list_project_tags service ~actor id
  in
  let upsert_project_tag id tag actor body _ =
    Workspace_service.upsert_project_tag service ~actor id tag body
  in
  let delete_project_tag id tag actor _ =
    Workspace_service.delete_project_tag service ~actor id tag
  in
  let response ?status description codec = Response.json ?status ~description codec in
  [
    Endpoint.get ~auth ~tags
      Route.(root / "api" / "me")
      me
      ~response:(response "Current user" Workspace_dto.me_codec)
      ~summary:"Current user" ~operation_id:"getMe";
    Endpoint.get ~auth ~tags
      Route.(root / "api" / "teams")
      list_teams
      ~response:(response "Teams" Workspace_dto.team_list_codec)
      ~operation_id:"listTeams";
    Endpoint.post ~auth ~tags
      Route.(root / "api" / "teams")
      create_team ~body:Workspace_dto.create_team_body
      ~response:(response ~status:`Created "Created team" Workspace_dto.team_codec)
      ~summary:"Create a team" ~operation_id:"createTeam";
    Endpoint.get ~auth ~tags
      (team Route.(root))
      get_team
      ~response:(response "Team" Workspace_dto.team_codec)
      ~summary:"Get a team" ~operation_id:"getTeam";
    Endpoint.patch ~auth ~tags
      (team Route.(root))
      update_team ~body:Workspace_dto.update_team_body
      ~response:(response "Updated team" Workspace_dto.team_codec)
      ~summary:"Update a team" ~operation_id:"updateTeam";
    Endpoint.delete ~auth ~tags
      (team Route.(root))
      delete_team ~response:(Response.no_content ()) ~summary:"Delete a team"
      ~operation_id:"deleteTeam";
    Endpoint.get ~auth ~tags
      (team Route.(root / "members"))
      list_team_members
      ~response:(response "Team members" Workspace_dto.team_member_list_codec)
      ~operation_id:"listTeamMembers";
    Endpoint.get ~auth ~tags
      (team Route.(root / "users"))
      list_team_users
      ~response:(response "Team users" Workspace_dto.user_directory_codec)
      ~operation_id:"listTeamUsers";
    Endpoint.put ~auth ~tags
      (team Route.(root / "members" /: member_id))
      upsert_team_member ~body:Workspace_dto.member_body
      ~response:(response "Team members" Workspace_dto.team_member_list_codec)
      ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember";
    Endpoint.delete ~auth ~tags
      (team Route.(root / "members" /: member_id))
      remove_team_member ~response:(Response.no_content ())
      ~summary:"Remove a team member" ~operation_id:"removeTeamMember";
    Endpoint.get ~auth ~tags
      (team Route.(root / "projects"))
      list_team_projects
      ~response:(response "Projects" Workspace_dto.project_list_codec)
      ~operation_id:"listTeamProjects";
    Endpoint.post ~auth ~tags
      (team Route.(root / "projects"))
      create_project ~body:Workspace_dto.create_project_body
      ~response:
        (response ~status:`Created "Created project" Workspace_dto.project_codec)
      ~summary:"Create a project" ~operation_id:"createProject";
    Endpoint.get ~auth ~tags
      Route.(root / "api" / "projects")
      list_projects
      ~response:(response "Projects" Workspace_dto.project_list_codec)
      ~operation_id:"listProjects";
    Endpoint.get ~auth ~tags
      (project Route.(root))
      get_project
      ~response:(response "Project" Workspace_dto.project_codec)
      ~summary:"Get a project" ~operation_id:"getProject";
    Endpoint.patch ~auth ~tags
      (project Route.(root))
      update_project ~body:Workspace_dto.update_project_body
      ~response:(response "Updated project" Workspace_dto.project_codec)
      ~summary:"Update a project" ~operation_id:"updateProject";
    Endpoint.delete ~auth ~tags
      (project Route.(root))
      delete_project ~response:(Response.no_content ()) ~summary:"Delete a project"
      ~operation_id:"deleteProject";
    Endpoint.get ~auth ~tags
      (project Route.(root / "members"))
      list_project_members
      ~response:(response "Project members" Workspace_dto.project_member_list_codec)
      ~operation_id:"listProjectMembers";
    Endpoint.get ~auth ~tags
      (project Route.(root / "users"))
      list_project_users
      ~response:(response "Project users" Workspace_dto.user_directory_codec)
      ~operation_id:"listProjectUsers";
    Endpoint.put ~auth ~tags
      (project Route.(root / "members" /: member_id))
      upsert_project_member ~body:Workspace_dto.member_body
      ~response:(response "Project members" Workspace_dto.project_member_list_codec)
      ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember";
    Endpoint.delete ~auth ~tags
      (project Route.(root / "members" /: member_id))
      remove_project_member ~response:(Response.no_content ())
      ~summary:"Remove a project member" ~operation_id:"removeProjectMember";
    Endpoint.get ~auth ~tags
      (project Route.(root / "tags"))
      list_project_tags
      ~response:(response "Project tags" Workspace_dto.project_tag_list_codec)
      ~operation_id:"listProjectTags";
    Endpoint.put ~auth ~tags
      (project Route.(root / "tags" /: tag_name))
      upsert_project_tag ~body:Workspace_dto.tag_body
      ~response:(response "Project tag" Workspace_dto.project_tag_codec)
      ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag";
    Endpoint.delete ~auth ~tags
      (project Route.(root / "tags" /: tag_name))
      delete_project_tag ~response:(Response.no_content ())
      ~summary:"Delete a project tag" ~operation_id:"deleteProjectTag";
  ]

let routes ~auth ~find_user ~service =
  endpoints ~auth ~find_user service |> Endpoint.dream_routes
