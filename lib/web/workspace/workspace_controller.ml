(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = Realworld.user Authentication.scheme

let user_id (authenticated : Realworld.user Authentication.authenticated) =
  (Authentication.principal authenticated : Realworld.user).id

let team_id =
  Route.param ~name:"team" ~description:"Team identifier" Parameter.Codec.int64

let project_id =
  Route.param ~name:"project" ~description:"Project identifier" Parameter.Codec.int64

let member_id =
  Route.param ~name:"user" ~description:"User identifier" Parameter.Codec.int64

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Parameter.Codec.(refine Tag_name.parse string)

let endpoints ~(auth : authentication)
    ~(find_user : User_id.t -> Realworld_user.t option App_effect.t)
    (service : Workspace_service.t) =
  let group = Endpoint.group ~prefix:[ "api" ] ~tags:[ "Workspace" ] () in
  let required = auth.required in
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
             ~username:(Username.to_string user.Realworld_user.username)
             ~email:(Email.to_string user.Realworld_user.email)
             view)
  in
  let create_team context =
    let (request : Workspace_dto.create_team_input) = Handler_context.body context in
    service.create_team ~actor:(actor context) request.slug request.name
  in
  let list_teams context = service.list_teams ~actor:(actor context) in
  let get_team id context =
    service.get_team ~actor:(actor context) (Team_id.of_int64 id)
  in
  let update_team id context =
    let (request : Workspace_dto.update_team_input) = Handler_context.body context in
    service.update_team ~actor:(actor context) (Team_id.of_int64 id) request.name
  in
  let delete_team id context =
    service.delete_team ~actor:(actor context) (Team_id.of_int64 id)
  in
  let list_team_members id context =
    service.list_team_members ~actor:(actor context) (Team_id.of_int64 id)
  in
  let list_team_users id context =
    service.list_team_users ~actor:(actor context) (Team_id.of_int64 id)
  in
  let upsert_team_member id user context =
    let (request : Workspace_dto.member_input) = Handler_context.body context in
    let open App_effect.Syntax in
    let* () =
      service.upsert_team_member ~actor:(actor context) (Team_id.of_int64 id)
        (User_id.of_int64 user) request.role
    in
    service.list_team_members ~actor:(actor context) (Team_id.of_int64 id)
  in
  let remove_team_member id user context =
    service.remove_team_member ~actor:(actor context) (Team_id.of_int64 id)
      (User_id.of_int64 user)
  in
  let create_project id context =
    let (request : Workspace_dto.create_project_input) = Handler_context.body context in
    service.create_project ~actor:(actor context) (Team_id.of_int64 id) request.slug
      request.name request.description
  in
  let list_team_projects id context =
    service.list_team_projects ~actor:(actor context) (Team_id.of_int64 id)
  in
  let list_projects context = service.list_projects ~actor:(actor context) in
  let get_project id context =
    service.get_project ~actor:(actor context) (Project_id.of_int64 id)
  in
  let update_project id context =
    let (request : Workspace_dto.update_project_input) = Handler_context.body context in
    service.update_project ~actor:(actor context) (Project_id.of_int64 id) request.name
      request.description
  in
  let delete_project id context =
    service.delete_project ~actor:(actor context) (Project_id.of_int64 id)
  in
  let list_project_members id context =
    service.list_project_members ~actor:(actor context) (Project_id.of_int64 id)
  in
  let list_project_users id context =
    service.list_project_users ~actor:(actor context) (Project_id.of_int64 id)
  in
  let upsert_project_member id user context =
    let (request : Workspace_dto.member_input) = Handler_context.body context in
    let open App_effect.Syntax in
    let* () =
      service.upsert_project_member ~actor:(actor context) (Project_id.of_int64 id)
        (User_id.of_int64 user) request.role
    in
    service.list_project_members ~actor:(actor context) (Project_id.of_int64 id)
  in
  let remove_project_member id user context =
    service.remove_project_member ~actor:(actor context) (Project_id.of_int64 id)
      (User_id.of_int64 user)
  in
  let list_project_tags id context =
    service.list_project_tags ~actor:(actor context) (Project_id.of_int64 id)
  in
  let upsert_project_tag id tag context =
    service.upsert_project_tag ~actor:(actor context) (Project_id.of_int64 id) tag
      (Handler_context.body context)
  in
  let delete_project_tag id tag context =
    service.delete_project_tag ~actor:(actor context) (Project_id.of_int64 id) tag
  in
  [
    Endpoint.Json.get
      Route.(root / "me")
      me ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Current user" Workspace_dto.me_codec)
      ~summary:"Current user" ~operation_id:"getMe" ~group;
    Endpoint.Json.get
      Route.(root / "teams")
      list_teams ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Teams" Workspace_dto.team_list_codec)
      ~summary:"List teams" ~operation_id:"listTeams" ~group;
    Endpoint.Json.post
      Route.(root / "teams")
      create_team ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.create_team_body
      ~response:
        (Endpoint.json_response ~status:`Created ~description:"Created team"
           Workspace_dto.team_codec)
      ~summary:"Create a team" ~operation_id:"createTeam" ~group;
    Endpoint.Json.get
      Route.(root / "teams" /: team_id)
      get_team ~auth:required ~request:Endpoint.no_request
      ~response:(Endpoint.json_response ~description:"Team" Workspace_dto.team_codec)
      ~summary:"Get a team" ~operation_id:"getTeam" ~group;
    Endpoint.Json.patch
      Route.(root / "teams" /: team_id)
      update_team ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.update_team_body
      ~response:
        (Endpoint.json_response ~description:"Updated team" Workspace_dto.team_codec)
      ~summary:"Update a team" ~operation_id:"updateTeam" ~group;
    Endpoint.No_content.delete
      Route.(root / "teams" /: team_id)
      delete_team ~auth:required ~request:Endpoint.no_request ~summary:"Delete a team"
      ~operation_id:"deleteTeam" ~group;
    Endpoint.Json.get
      Route.(root / "teams" /: team_id / "members")
      list_team_members ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Team members"
           Workspace_dto.team_member_list_codec)
      ~summary:"List team members" ~operation_id:"listTeamMembers" ~group;
    Endpoint.Json.get
      Route.(root / "teams" /: team_id / "users")
      list_team_users ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Team users"
           Workspace_dto.user_directory_codec)
      ~summary:"List team users" ~operation_id:"listTeamUsers" ~group;
    Endpoint.Json.put
      Route.(root / "teams" /: team_id / "members" /: member_id)
      upsert_team_member ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.member_body
      ~response:
        (Endpoint.json_response ~description:"Team members"
           Workspace_dto.team_member_list_codec)
      ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember" ~group;
    Endpoint.No_content.delete
      Route.(root / "teams" /: team_id / "members" /: member_id)
      remove_team_member ~auth:required ~request:Endpoint.no_request
      ~summary:"Remove a team member" ~operation_id:"removeTeamMember" ~group;
    Endpoint.Json.get
      Route.(root / "teams" /: team_id / "projects")
      list_team_projects ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Projects" Workspace_dto.project_list_codec)
      ~summary:"List team projects" ~operation_id:"listTeamProjects" ~group;
    Endpoint.Json.post
      Route.(root / "teams" /: team_id / "projects")
      create_project ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.create_project_body
      ~response:
        (Endpoint.json_response ~status:`Created ~description:"Created project"
           Workspace_dto.project_codec)
      ~summary:"Create a project" ~operation_id:"createProject" ~group;
    Endpoint.Json.get
      Route.(root / "projects")
      list_projects ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Projects" Workspace_dto.project_list_codec)
      ~summary:"List projects" ~operation_id:"listProjects" ~group;
    Endpoint.Json.get
      Route.(root / "projects" /: project_id)
      get_project ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project" Workspace_dto.project_codec)
      ~summary:"Get a project" ~operation_id:"getProject" ~group;
    Endpoint.Json.patch
      Route.(root / "projects" /: project_id)
      update_project ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.update_project_body
      ~response:
        (Endpoint.json_response ~description:"Updated project"
           Workspace_dto.project_codec)
      ~summary:"Update a project" ~operation_id:"updateProject" ~group;
    Endpoint.No_content.delete
      Route.(root / "projects" /: project_id)
      delete_project ~auth:required ~request:Endpoint.no_request
      ~summary:"Delete a project" ~operation_id:"deleteProject" ~group;
    Endpoint.Json.get
      Route.(root / "projects" /: project_id / "members")
      list_project_members ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project members"
           Workspace_dto.project_member_list_codec)
      ~summary:"List project members" ~operation_id:"listProjectMembers" ~group;
    Endpoint.Json.get
      Route.(root / "projects" /: project_id / "users")
      list_project_users ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project users"
           Workspace_dto.user_directory_codec)
      ~summary:"List project users" ~operation_id:"listProjectUsers" ~group;
    Endpoint.Json.put
      Route.(root / "projects" /: project_id / "members" /: member_id)
      upsert_project_member ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.member_body
      ~response:
        (Endpoint.json_response ~description:"Project members"
           Workspace_dto.project_member_list_codec)
      ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember"
      ~group;
    Endpoint.No_content.delete
      Route.(root / "projects" /: project_id / "members" /: member_id)
      remove_project_member ~auth:required ~request:Endpoint.no_request
      ~summary:"Remove a project member" ~operation_id:"removeProjectMember" ~group;
    Endpoint.Json.get
      Route.(root / "projects" /: project_id / "tags")
      list_project_tags ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project tags"
           Workspace_dto.project_tag_list_codec)
      ~summary:"List project tags" ~operation_id:"listProjectTags" ~group;
    Endpoint.Json.put
      Route.(root / "projects" /: project_id / "tags" /: tag_name)
      upsert_project_tag ~auth:required ~request:Endpoint.no_request
      ~body:Workspace_dto.tag_body
      ~response:
        (Endpoint.json_response ~description:"Project tag"
           Workspace_dto.project_tag_codec)
      ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag" ~group;
    Endpoint.No_content.delete
      Route.(root / "projects" /: project_id / "tags" /: tag_name)
      delete_project_tag ~auth:required ~request:Endpoint.no_request
      ~summary:"Delete a project tag" ~operation_id:"deleteProjectTag" ~group;
  ]

let routes ~auth ~find_user ~service =
  endpoints ~auth ~find_user service |> Endpoint.dream_routes
