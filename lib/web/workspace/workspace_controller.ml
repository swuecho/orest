(* HTTP delivery for the workspace feature: teams, projects, membership, and the tag
   catalogue. Controllers validate inputs and invoke the workspace service; they contain
   no persistence or policy. *)

type authentication = Account.t Authentication.scheme

let user_id (authenticated : Account.t Authentication.authenticated) =
  (Authentication.principal authenticated : Account.t).id

let team_id =
  Route.param ~name:"team" ~description:"Team identifier"
    Request_decoder.Codec.(map Team_id.of_int64 id)

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Request_decoder.Codec.(map Project_id.of_int64 id)

let member_id =
  Route.param ~name:"user" ~description:"User identifier"
    Request_decoder.Codec.(map User_id.of_int64 id)

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Request_decoder.Codec.(refine Tag_name.parse string)

let endpoints ~(auth : authentication)
    ~(find_user : User_id.t -> Account.t option App_effect.t)
    (service : Workspace_service.t) =
  let group = Endpoint.group ~prefix:[ "api" ] ~tags:[ "Workspace" ] () in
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
  [
    Api.get
      Route.(root / "me")
      me ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Current user" Workspace_dto.me_codec)
      ~summary:"Current user" ~operation_id:"getMe";
    Api.get
      Route.(root / "teams")
      list_teams ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Teams" Workspace_dto.team_list_codec)
      ~summary:"List teams" ~operation_id:"listTeams";
    Api.post
      Route.(root / "teams")
      create_team ~request:Endpoint.no_request ~body:Workspace_dto.create_team_body
      ~response:
        (Endpoint.json_response ~status:`Created ~description:"Created team"
           Workspace_dto.team_codec)
      ~summary:"Create a team" ~operation_id:"createTeam";
    Api.get
      Route.(root / "teams" /: team_id)
      get_team ~request:Endpoint.no_request
      ~response:(Endpoint.json_response ~description:"Team" Workspace_dto.team_codec)
      ~summary:"Get a team" ~operation_id:"getTeam";
    Api.patch
      Route.(root / "teams" /: team_id)
      update_team ~request:Endpoint.no_request ~body:Workspace_dto.update_team_body
      ~response:
        (Endpoint.json_response ~description:"Updated team" Workspace_dto.team_codec)
      ~summary:"Update a team" ~operation_id:"updateTeam";
    Api.delete_no_content
      Route.(root / "teams" /: team_id)
      delete_team ~request:Endpoint.no_request ~summary:"Delete a team"
      ~operation_id:"deleteTeam";
    Api.get
      Route.(root / "teams" /: team_id / "members")
      list_team_members ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Team members"
           Workspace_dto.team_member_list_codec)
      ~summary:"List team members" ~operation_id:"listTeamMembers";
    Api.get
      Route.(root / "teams" /: team_id / "users")
      list_team_users ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Team users"
           Workspace_dto.user_directory_codec)
      ~summary:"List team users" ~operation_id:"listTeamUsers";
    Api.put
      Route.(root / "teams" /: team_id / "members" /: member_id)
      upsert_team_member ~request:Endpoint.no_request ~body:Workspace_dto.member_body
      ~response:
        (Endpoint.json_response ~description:"Team members"
           Workspace_dto.team_member_list_codec)
      ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember";
    Api.delete_no_content
      Route.(root / "teams" /: team_id / "members" /: member_id)
      remove_team_member ~request:Endpoint.no_request ~summary:"Remove a team member"
      ~operation_id:"removeTeamMember";
    Api.get
      Route.(root / "teams" /: team_id / "projects")
      list_team_projects ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Projects" Workspace_dto.project_list_codec)
      ~summary:"List team projects" ~operation_id:"listTeamProjects";
    Api.post
      Route.(root / "teams" /: team_id / "projects")
      create_project ~request:Endpoint.no_request
      ~body:Workspace_dto.create_project_body
      ~response:
        (Endpoint.json_response ~status:`Created ~description:"Created project"
           Workspace_dto.project_codec)
      ~summary:"Create a project" ~operation_id:"createProject";
    Api.get
      Route.(root / "projects")
      list_projects ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Projects" Workspace_dto.project_list_codec)
      ~summary:"List projects" ~operation_id:"listProjects";
    Api.get
      Route.(root / "projects" /: project_id)
      get_project ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project" Workspace_dto.project_codec)
      ~summary:"Get a project" ~operation_id:"getProject";
    Api.patch
      Route.(root / "projects" /: project_id)
      update_project ~request:Endpoint.no_request
      ~body:Workspace_dto.update_project_body
      ~response:
        (Endpoint.json_response ~description:"Updated project"
           Workspace_dto.project_codec)
      ~summary:"Update a project" ~operation_id:"updateProject";
    Api.delete_no_content
      Route.(root / "projects" /: project_id)
      delete_project ~request:Endpoint.no_request ~summary:"Delete a project"
      ~operation_id:"deleteProject";
    Api.get
      Route.(root / "projects" /: project_id / "members")
      list_project_members ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project members"
           Workspace_dto.project_member_list_codec)
      ~summary:"List project members" ~operation_id:"listProjectMembers";
    Api.get
      Route.(root / "projects" /: project_id / "users")
      list_project_users ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project users"
           Workspace_dto.user_directory_codec)
      ~summary:"List project users" ~operation_id:"listProjectUsers";
    Api.put
      Route.(root / "projects" /: project_id / "members" /: member_id)
      upsert_project_member ~request:Endpoint.no_request ~body:Workspace_dto.member_body
      ~response:
        (Endpoint.json_response ~description:"Project members"
           Workspace_dto.project_member_list_codec)
      ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember";
    Api.delete_no_content
      Route.(root / "projects" /: project_id / "members" /: member_id)
      remove_project_member ~request:Endpoint.no_request
      ~summary:"Remove a project member" ~operation_id:"removeProjectMember";
    Api.get
      Route.(root / "projects" /: project_id / "tags")
      list_project_tags ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Project tags"
           Workspace_dto.project_tag_list_codec)
      ~summary:"List project tags" ~operation_id:"listProjectTags";
    Api.put
      Route.(root / "projects" /: project_id / "tags" /: tag_name)
      upsert_project_tag ~request:Endpoint.no_request ~body:Workspace_dto.tag_body
      ~response:
        (Endpoint.json_response ~description:"Project tag"
           Workspace_dto.project_tag_codec)
      ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag";
    Api.delete_no_content
      Route.(root / "projects" /: project_id / "tags" /: tag_name)
      delete_project_tag ~request:Endpoint.no_request ~summary:"Delete a project tag"
      ~operation_id:"deleteProjectTag";
  ]

let routes ~auth ~find_user ~service =
  endpoints ~auth ~find_user service |> Endpoint.dream_routes
