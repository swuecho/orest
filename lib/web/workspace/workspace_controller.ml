(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = Account.t Authentication.scheme

let user_id (authenticated : Account.t Authentication.authenticated) =
  (Authentication.principal authenticated : Account.t).id

let team_id =
  Route.param ~name:"team" ~description:"Team identifier"
    Request_decoder.Codec.(map Team_id.of_int64 (brand ~component:"TeamId" id))

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Request_decoder.Codec.(map Project_id.of_int64 (brand ~component:"ProjectId" id))

let member_id =
  Route.param ~name:"user" ~description:"User identifier"
    Request_decoder.Codec.(map User_id.of_int64 (brand ~component:"UserId" id))

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Request_decoder.Codec.(refine Tag_name.parse string)

(* Name the two shared resource prefixes once, so routes under them omit the repeated
   collection and identifier segments and their handlers take the id first. *)
let team route = Route.scope Route.(root / "teams" /: team_id) route
let project route = Route.scope Route.(root / "projects" /: project_id) route

let endpoints ~(auth : authentication)
    ~(find_user : User_id.t -> Account.t option App_effect.t)
    (service : Workspace_service.t) =
  let group = Group.make ~prefix:[ "api" ] ~tags:[ "Workspace" ] () in
  let required = auth.required in
  let module Api = Endpoint.Controller.Make (struct
    type context = Account.t Authentication.authenticated

    let auth = required
    let group = Some group
  end) in
  let actor context = user_id (Handler_context.auth context) in
  let me context =
    let open App_effect.Syntax in
    let* view = service.me ~actor:(actor context) in
    let* user = find_user (actor context) in
    match user with
    | None -> App_effect.fail (App_error.Not_found "user")
    | Some user ->
        App_effect.return
          (Workspace_dto.me_of ~user_id:(actor context)
             ~username:(Username.to_string user.Account.username)
             ~email:(Email.to_string user.Account.email)
             view)
  in
  let create_team context =
    let (request : Workspace_dto.create_team_input) = Handler_context.body context in
    service.create_team ~actor:(actor context) request.slug request.name
  in
  let list_teams context = service.list_teams ~actor:(actor context) in
  let get_team id context = service.get_team ~actor:(actor context) id in
  let update_team id context =
    let (request : Workspace_dto.update_team_input) = Handler_context.body context in
    service.update_team ~actor:(actor context) id request.name
  in
  let delete_team id context = service.delete_team ~actor:(actor context) id in
  let list_team_members id context =
    service.list_team_members ~actor:(actor context) id
  in
  let list_team_users id context = service.list_team_users ~actor:(actor context) id in
  let upsert_team_member id user context =
    let (request : Workspace_dto.member_input) = Handler_context.body context in
    let open App_effect.Syntax in
    let* () = service.upsert_team_member ~actor:(actor context) id user request.role in
    service.list_team_members ~actor:(actor context) id
  in
  let remove_team_member id user context =
    service.remove_team_member ~actor:(actor context) id user
  in
  let create_project id context =
    let (request : Workspace_dto.create_project_input) = Handler_context.body context in
    service.create_project ~actor:(actor context) id request.slug request.name
      request.description
  in
  let list_team_projects id context =
    service.list_team_projects ~actor:(actor context) id
  in
  let list_projects context = service.list_projects ~actor:(actor context) in
  let get_project id context = service.get_project ~actor:(actor context) id in
  let update_project id context =
    let (request : Workspace_dto.update_project_input) = Handler_context.body context in
    service.update_project ~actor:(actor context) id request.name request.description
  in
  let delete_project id context = service.delete_project ~actor:(actor context) id in
  let list_project_members id context =
    service.list_project_members ~actor:(actor context) id
  in
  let list_project_users id context =
    service.list_project_users ~actor:(actor context) id
  in
  let upsert_project_member id user context =
    let (request : Workspace_dto.member_input) = Handler_context.body context in
    let open App_effect.Syntax in
    let* () =
      service.upsert_project_member ~actor:(actor context) id user request.role
    in
    service.list_project_members ~actor:(actor context) id
  in
  let remove_project_member id user context =
    service.remove_project_member ~actor:(actor context) id user
  in
  let list_project_tags id context =
    service.list_project_tags ~actor:(actor context) id
  in
  let upsert_project_tag id tag context =
    service.upsert_project_tag ~actor:(actor context) id tag
      (Handler_context.body context)
  in
  let delete_project_tag id tag context =
    service.delete_project_tag ~actor:(actor context) id tag
  in
  let response ?status description codec =
    Response.json ?status ~description codec
  in
  [
    Api.get
      Route.(root / "me")
      me ~response:(response "Current user" Workspace_dto.me_codec)
      ~summary:"Current user" ~operation_id:"getMe";
    Api.get
      Route.(root / "teams")
      list_teams ~response:(response "Teams" Workspace_dto.team_list_codec)
      ~operation_id:"listTeams";
    Api.post
      Route.(root / "teams")
      create_team ~body:Workspace_dto.create_team_body
      ~response:(response ~status:`Created "Created team" Workspace_dto.team_codec)
      ~summary:"Create a team" ~operation_id:"createTeam";
    Api.get
      (team Route.(root))
      get_team ~response:(response "Team" Workspace_dto.team_codec)
      ~summary:"Get a team" ~operation_id:"getTeam";
    Api.patch
      (team Route.(root))
      update_team ~body:Workspace_dto.update_team_body
      ~response:(response "Updated team" Workspace_dto.team_codec)
      ~summary:"Update a team" ~operation_id:"updateTeam";
    Api.delete
      (team Route.(root))
      delete_team ~response:(Response.no_content ())
      ~summary:"Delete a team" ~operation_id:"deleteTeam";
    Api.get
      (team Route.(root / "members"))
      list_team_members
      ~response:(response "Team members" Workspace_dto.team_member_list_codec)
      ~operation_id:"listTeamMembers";
    Api.get
      (team Route.(root / "users"))
      list_team_users ~response:(response "Team users" Workspace_dto.user_directory_codec)
      ~operation_id:"listTeamUsers";
    Api.put
      (team Route.(root / "members" /: member_id))
      upsert_team_member ~body:Workspace_dto.member_body
      ~response:(response "Team members" Workspace_dto.team_member_list_codec)
      ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember";
    Api.delete
      (team Route.(root / "members" /: member_id))
      remove_team_member ~response:(Response.no_content ())
      ~summary:"Remove a team member" ~operation_id:"removeTeamMember";
    Api.get
      (team Route.(root / "projects"))
      list_team_projects
      ~response:(response "Projects" Workspace_dto.project_list_codec)
      ~operation_id:"listTeamProjects";
    Api.post
      (team Route.(root / "projects"))
      create_project ~body:Workspace_dto.create_project_body
      ~response:(response ~status:`Created "Created project" Workspace_dto.project_codec)
      ~summary:"Create a project" ~operation_id:"createProject";
    Api.get
      Route.(root / "projects")
      list_projects ~response:(response "Projects" Workspace_dto.project_list_codec)
      ~operation_id:"listProjects";
    Api.get
      (project Route.(root))
      get_project ~response:(response "Project" Workspace_dto.project_codec)
      ~summary:"Get a project" ~operation_id:"getProject";
    Api.patch
      (project Route.(root))
      update_project ~body:Workspace_dto.update_project_body
      ~response:(response "Updated project" Workspace_dto.project_codec)
      ~summary:"Update a project" ~operation_id:"updateProject";
    Api.delete
      (project Route.(root))
      delete_project ~response:(Response.no_content ())
      ~summary:"Delete a project" ~operation_id:"deleteProject";
    Api.get
      (project Route.(root / "members"))
      list_project_members
      ~response:(response "Project members" Workspace_dto.project_member_list_codec)
      ~operation_id:"listProjectMembers";
    Api.get
      (project Route.(root / "users"))
      list_project_users
      ~response:(response "Project users" Workspace_dto.user_directory_codec)
      ~operation_id:"listProjectUsers";
    Api.put
      (project Route.(root / "members" /: member_id))
      upsert_project_member ~body:Workspace_dto.member_body
      ~response:(response "Project members" Workspace_dto.project_member_list_codec)
      ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember";
    Api.delete
      (project Route.(root / "members" /: member_id))
      remove_project_member ~response:(Response.no_content ())
      ~summary:"Remove a project member" ~operation_id:"removeProjectMember";
    Api.get
      (project Route.(root / "tags"))
      list_project_tags ~response:(response "Project tags" Workspace_dto.project_tag_list_codec)
      ~operation_id:"listProjectTags";
    Api.put
      (project Route.(root / "tags" /: tag_name))
      upsert_project_tag ~body:Workspace_dto.tag_body
      ~response:(response "Project tag" Workspace_dto.project_tag_codec)
      ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag";
    Api.delete
      (project Route.(root / "tags" /: tag_name))
      delete_project_tag ~response:(Response.no_content ())
      ~summary:"Delete a project tag" ~operation_id:"deleteProjectTag";
  ]

let routes ~auth ~find_user ~service =
  endpoints ~auth ~find_user service |> Endpoint.dream_routes
