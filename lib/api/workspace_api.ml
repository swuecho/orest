(* The workspace feature's wire contract: teams, projects, membership, and the tag
   catalogue, one spec per operation, implemented in [Workspace_controller]. *)

let team_id =
  Route.param ~name:"team" ~description:"Team identifier"
    (Scalar_codec.branded_id ~component:"TeamId" ~of_int64:Team_id.of_int64
       ~to_int64:Team_id.to_int64)

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    (Scalar_codec.branded_id ~component:"ProjectId" ~of_int64:Project_id.of_int64
       ~to_int64:Project_id.to_int64)

let member_id =
  Route.param ~name:"user" ~description:"User identifier"
    (Scalar_codec.branded_id ~component:"UserId" ~of_int64:User_id.of_int64
       ~to_int64:User_id.to_int64)

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)

module Shared = struct
  include Spec.Defaults

  let tags = [ "Workspace" ]
  let security = Api_security.bearer.required
end

module Api = Spec.Scope (struct
  include Shared

  let scope route = Route.scope Route.(root / "api") route
end)

module Team = Spec.Scope (struct
  include Shared

  type 'a prefix = Team_id.t -> 'a

  let scope route = Route.scope Route.(root / "api" / "teams" /: team_id) route
end)

module Project = Spec.Scope (struct
  include Shared

  type 'a prefix = Project_id.t -> 'a

  let scope route = Route.scope Route.(root / "api" / "projects" /: project_id) route
end)

let response ?status description codec = Response.json ?status ~description codec

let get_me () =
  Api.get
    ~response:(response "Current user" Workspace_dto.me_codec)
    ~summary:"Current user" ~operation_id:"getMe"
    Route.(root / "me")

let list_teams () =
  Api.get
    ~response:(response "Teams" Workspace_dto.team_list_codec)
    ~operation_id:"listTeams"
    Route.(root / "teams")

let create_team () =
  Api.post ~body:Workspace_dto.create_team_body
    ~response:(response ~status:`Created "Created team" Workspace_dto.team_codec)
    ~summary:"Create a team" ~operation_id:"createTeam"
    Route.(root / "teams")

let get_team () =
  Team.get
    ~response:(response "Team" Workspace_dto.team_codec)
    ~summary:"Get a team" ~operation_id:"getTeam" Route.root

let update_team () =
  Team.patch ~body:Workspace_dto.update_team_body
    ~response:(response "Updated team" Workspace_dto.team_codec)
    ~summary:"Update a team" ~operation_id:"updateTeam" Route.root

let delete_team () =
  Team.delete ~response:(Response.no_content ()) ~summary:"Delete a team"
    ~operation_id:"deleteTeam" Route.root

let list_team_members () =
  Team.get
    ~response:(response "Team members" Workspace_dto.team_member_list_codec)
    ~operation_id:"listTeamMembers"
    Route.(root / "members")

let list_team_users () =
  Team.get
    ~response:(response "Team users" Workspace_dto.user_directory_codec)
    ~operation_id:"listTeamUsers"
    Route.(root / "users")

let upsert_team_member () =
  Team.put ~body:Workspace_dto.member_body
    ~response:(response "Team members" Workspace_dto.team_member_list_codec)
    ~summary:"Add or update a team member" ~operation_id:"upsertTeamMember"
    Route.(root / "members" /: member_id)

let remove_team_member () =
  Team.delete ~response:(Response.no_content ()) ~summary:"Remove a team member"
    ~operation_id:"removeTeamMember"
    Route.(root / "members" /: member_id)

let list_team_projects () =
  Team.get
    ~response:(response "Projects" Workspace_dto.project_list_codec)
    ~operation_id:"listTeamProjects"
    Route.(root / "projects")

let create_project () =
  Team.post ~body:Workspace_dto.create_project_body
    ~response:(response ~status:`Created "Created project" Workspace_dto.project_codec)
    ~summary:"Create a project" ~operation_id:"createProject"
    Route.(root / "projects")

let list_projects () =
  Api.get
    ~response:(response "Projects" Workspace_dto.project_list_codec)
    ~operation_id:"listProjects"
    Route.(root / "projects")

let get_project () =
  Project.get
    ~response:(response "Project" Workspace_dto.project_codec)
    ~summary:"Get a project" ~operation_id:"getProject" Route.root

let update_project () =
  Project.patch ~body:Workspace_dto.update_project_body
    ~response:(response "Updated project" Workspace_dto.project_codec)
    ~summary:"Update a project" ~operation_id:"updateProject" Route.root

let delete_project () =
  Project.delete ~response:(Response.no_content ()) ~summary:"Delete a project"
    ~operation_id:"deleteProject" Route.root

let list_project_members () =
  Project.get
    ~response:(response "Project members" Workspace_dto.project_member_list_codec)
    ~operation_id:"listProjectMembers"
    Route.(root / "members")

let list_project_users () =
  Project.get
    ~response:(response "Project users" Workspace_dto.user_directory_codec)
    ~operation_id:"listProjectUsers"
    Route.(root / "users")

let upsert_project_member () =
  Project.put ~body:Workspace_dto.member_body
    ~response:(response "Project members" Workspace_dto.project_member_list_codec)
    ~summary:"Add or update a project member" ~operation_id:"upsertProjectMember"
    Route.(root / "members" /: member_id)

let remove_project_member () =
  Project.delete ~response:(Response.no_content ()) ~summary:"Remove a project member"
    ~operation_id:"removeProjectMember"
    Route.(root / "members" /: member_id)

let list_project_tags () =
  Project.get
    ~response:(response "Project tags" Workspace_dto.project_tag_list_codec)
    ~operation_id:"listProjectTags"
    Route.(root / "tags")

let upsert_project_tag () =
  Project.put ~body:Workspace_dto.tag_body
    ~response:(response "Project tag" Workspace_dto.project_tag_codec)
    ~summary:"Add or update a project tag" ~operation_id:"upsertProjectTag"
    Route.(root / "tags" /: tag_name)

let delete_project_tag () =
  Project.delete ~response:(Response.no_content ()) ~summary:"Delete a project tag"
    ~operation_id:"deleteProjectTag"
    Route.(root / "tags" /: tag_name)
