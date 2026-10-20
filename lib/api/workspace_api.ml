(* The workspace feature's wire contract: teams, projects, membership, and the tag
   catalogue, one spec per operation, implemented in [Workspace_controller]. *)

let team_id =
  Route.param ~name:"team" ~description:"Team identifier"
    Scalar_codec.(map Team_id.of_int64 Team_id.to_int64 (brand ~component:"TeamId" id))

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Scalar_codec.(
      map Project_id.of_int64 Project_id.to_int64 (brand ~component:"ProjectId" id))

let member_id =
  Route.param ~name:"user" ~description:"User identifier"
    Scalar_codec.(map User_id.of_int64 User_id.to_int64 (brand ~component:"UserId" id))

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)

(* Name the two shared resource prefixes once, so routes under them omit the repeated
   collection and identifier segments and their handlers take the id first. A prefix is
   a function, not a value; {!Route.scope} documents why. *)
let team route = Route.scope Route.(root / "api" / "teams" /: team_id) route
let project route = Route.scope Route.(root / "api" / "projects" /: project_id) route
let tags = [ "Workspace" ]
let response ?status description codec = Response.json ?status ~description codec

let get_me () =
  Spec.get ~tags
    ~response:(response "Current user" Workspace_dto.me_codec)
    ~summary:"Current user" ~operation_id:"getMe" ~security:Api_security.bearer.required
    Route.(root / "api" / "me")

let list_teams () =
  Spec.get ~tags
    ~response:(response "Teams" Workspace_dto.team_list_codec)
    ~operation_id:"listTeams" ~security:Api_security.bearer.required
    Route.(root / "api" / "teams")

let create_team () =
  Spec.post ~tags ~body:Workspace_dto.create_team_body
    ~response:(response ~status:`Created "Created team" Workspace_dto.team_codec)
    ~summary:"Create a team" ~operation_id:"createTeam"
    ~security:Api_security.bearer.required
    Route.(root / "api" / "teams")

let get_team () =
  Spec.get ~tags
    ~response:(response "Team" Workspace_dto.team_codec)
    ~summary:"Get a team" ~operation_id:"getTeam" ~security:Api_security.bearer.required
    (team Route.(root))

let update_team () =
  Spec.patch ~tags ~body:Workspace_dto.update_team_body
    ~response:(response "Updated team" Workspace_dto.team_codec)
    ~summary:"Update a team" ~operation_id:"updateTeam"
    ~security:Api_security.bearer.required
    (team Route.(root))

let delete_team () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete a team"
    ~operation_id:"deleteTeam" ~security:Api_security.bearer.required
    (team Route.(root))

let list_team_members () =
  Spec.get ~tags
    ~response:(response "Team members" Workspace_dto.team_member_list_codec)
    ~operation_id:"listTeamMembers" ~security:Api_security.bearer.required
    (team Route.(root / "members"))

let list_team_users () =
  Spec.get ~tags
    ~response:(response "Team users" Workspace_dto.user_directory_codec)
    ~operation_id:"listTeamUsers" ~security:Api_security.bearer.required
    (team Route.(root / "users"))

let upsert_team_member () =
  Spec.put ~tags ~body:Workspace_dto.member_body
    ~response:(response "Team members" Workspace_dto.team_member_list_codec)
    ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember"
    ~security:Api_security.bearer.required
    (team Route.(root / "members" /: member_id))

let remove_team_member () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Remove a team member"
    ~operation_id:"removeTeamMember" ~security:Api_security.bearer.required
    (team Route.(root / "members" /: member_id))

let list_team_projects () =
  Spec.get ~tags
    ~response:(response "Projects" Workspace_dto.project_list_codec)
    ~operation_id:"listTeamProjects" ~security:Api_security.bearer.required
    (team Route.(root / "projects"))

let create_project () =
  Spec.post ~tags ~body:Workspace_dto.create_project_body
    ~response:(response ~status:`Created "Created project" Workspace_dto.project_codec)
    ~summary:"Create a project" ~operation_id:"createProject"
    ~security:Api_security.bearer.required
    (team Route.(root / "projects"))

let list_projects () =
  Spec.get ~tags
    ~response:(response "Projects" Workspace_dto.project_list_codec)
    ~operation_id:"listProjects" ~security:Api_security.bearer.required
    Route.(root / "api" / "projects")

let get_project () =
  Spec.get ~tags
    ~response:(response "Project" Workspace_dto.project_codec)
    ~summary:"Get a project" ~operation_id:"getProject"
    ~security:Api_security.bearer.required
    (project Route.(root))

let update_project () =
  Spec.patch ~tags ~body:Workspace_dto.update_project_body
    ~response:(response "Updated project" Workspace_dto.project_codec)
    ~summary:"Update a project" ~operation_id:"updateProject"
    ~security:Api_security.bearer.required
    (project Route.(root))

let delete_project () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete a project"
    ~operation_id:"deleteProject" ~security:Api_security.bearer.required
    (project Route.(root))

let list_project_members () =
  Spec.get ~tags
    ~response:(response "Project members" Workspace_dto.project_member_list_codec)
    ~operation_id:"listProjectMembers" ~security:Api_security.bearer.required
    (project Route.(root / "members"))

let list_project_users () =
  Spec.get ~tags
    ~response:(response "Project users" Workspace_dto.user_directory_codec)
    ~operation_id:"listProjectUsers" ~security:Api_security.bearer.required
    (project Route.(root / "users"))

let upsert_project_member () =
  Spec.put ~tags ~body:Workspace_dto.member_body
    ~response:(response "Project members" Workspace_dto.project_member_list_codec)
    ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember"
    ~security:Api_security.bearer.required
    (project Route.(root / "members" /: member_id))

let remove_project_member () =
  Spec.delete ~tags ~response:(Response.no_content ())
    ~summary:"Remove a project member" ~operation_id:"removeProjectMember"
    ~security:Api_security.bearer.required
    (project Route.(root / "members" /: member_id))

let list_project_tags () =
  Spec.get ~tags
    ~response:(response "Project tags" Workspace_dto.project_tag_list_codec)
    ~operation_id:"listProjectTags" ~security:Api_security.bearer.required
    (project Route.(root / "tags"))

let upsert_project_tag () =
  Spec.put ~tags ~body:Workspace_dto.tag_body
    ~response:(response "Project tag" Workspace_dto.project_tag_codec)
    ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag"
    ~security:Api_security.bearer.required
    (project Route.(root / "tags" /: tag_name))

let delete_project_tag () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete a project tag"
    ~operation_id:"deleteProjectTag" ~security:Api_security.bearer.required
    (project Route.(root / "tags" /: tag_name))
