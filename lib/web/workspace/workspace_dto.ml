(* Wire types, validation, and codecs for teams, projects, membership, and the tag
   catalogue. Validation is pure; authorization lives in the workspace service. *)

type team = {
  id : int64; [@openapi.format "int64"]
  slug : string;
  name : string;
  is_personal : bool; [@key "isPersonal"]
  created_by : int64; [@key "createdBy"] [@openapi.format "int64"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Team"]

type team_member = {
  user_id : int64; [@key "userId"] [@openapi.format "int64"]
  role : string;
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "TeamMember"]

type project = {
  id : int64; [@openapi.format "int64"]
  team_id : int64; [@key "teamId"] [@openapi.format "int64"]
  slug : string;
  name : string;
  description : string option;
  created_by : int64; [@key "createdBy"] [@openapi.format "int64"]
  created_at : Timestamp.t; [@key "createdAt"]
  archived_at : Timestamp.t option; [@key "archivedAt"] [@default None]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Project"]

type project_member = {
  user_id : int64; [@key "userId"] [@openapi.format "int64"]
  role : string;
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ProjectMember"]

type user_summary = {
  id : int64; [@openapi.format "int64"]
  username : string;
  image : string option; [@default None]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "UserSummary"]

type project_tag = {
  name : string;
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool;
  position : int;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ProjectTag"]

type me_team = {
  id : int64; [@openapi.format "int64"]
  slug : string;
  name : string;
  role : string;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "MeTeam"]

type me_project = {
  id : int64; [@openapi.format "int64"]
  team_id : int64; [@key "teamId"] [@openapi.format "int64"]
  slug : string;
  name : string;
  role : string option;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "MeProject"]

type me = {
  id : int64; [@openapi.format "int64"]
  username : string;
  email : string;
  teams : me_team list;
  projects : me_project list;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Me"]

type create_team_request = { slug : string; name : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateTeamRequest"]

type update_team_request = { name : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateTeamRequest"]

type member_request = { role : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "MemberRequest"]

type create_project_request = {
  slug : string;
  name : string;
  description : string option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateProjectRequest"]

type update_project_request = {
  name : string;
  description : string option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateProjectRequest"]

type tag_request = {
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool option; [@default None]
  position : int option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "ProjectTagRequest"]

type create_team_input = { slug : Team_slug.t; name : string }
type update_team_input = { name : string }
type member_input = { role : Team_role.t }

type create_project_input = {
  slug : Project_slug.t;
  name : string;
  description : string option;
}

type update_project_input = { name : string; description : string option }

let validate_name field value =
  Validation.string ~field
    [
      (Validation.nonempty, "can't be blank");
      (Validation.maximum_length 120, "is too long");
    ]
    value

let validate_optional_text field value =
  Validation.optional
    (Validation.string ~field [ (Validation.maximum_length 4096, "is too long") ])
    value

let validate_create_team (request : create_team_request) =
  let open Result.Syntax in
  let+ slug = Validation.parsed ~field:"slug" Team_slug.parse request.slug
  and+ name = validate_name "name" request.name in
  ({ slug; name } : create_team_input)

let validate_update_team (request : update_team_request) =
  let open Result.Syntax in
  let+ name = validate_name "name" request.name in
  ({ name } : update_team_input)

let validate_member (request : member_request) =
  let open Result.Syntax in
  let+ role = Validation.parsed ~field:"role" Team_role.of_string request.role in
  ({ role } : member_input)

let validate_create_project (request : create_project_request) =
  let open Result.Syntax in
  let+ slug = Validation.parsed ~field:"slug" Project_slug.parse request.slug
  and+ name = validate_name "name" request.name
  and+ description = validate_optional_text "description" request.description in
  ({ slug; name; description } : create_project_input)

let validate_update_project (request : update_project_request) =
  let open Result.Syntax in
  let+ name = validate_name "name" request.name
  and+ description = validate_optional_text "description" request.description in
  ({ name; description } : update_project_input)

let validate_tag (request : tag_request) =
  let open Result.Syntax in
  let+ display_name = validate_optional_text "displayName" request.display_name
  and+ color = validate_optional_text "color" request.color in
  ({
     display_name;
     color;
     protected = Option.value request.protected ~default:false;
     position = Option.value request.position ~default:0;
   }
    : Workspace_service.tag_input)

let team_of (team : Team.t) : team =
  {
    id = Team_id.to_int64 team.id;
    slug = Team_slug.to_string team.slug;
    name = team.name;
    is_personal = team.is_personal;
    created_by = User_id.to_int64 team.created_by;
    created_at = team.created_at;
  }

let team_member_of (member : Team_member.t) : team_member =
  {
    user_id = User_id.to_int64 member.user_id;
    role = Team_role.to_string member.role;
    created_at = member.created_at;
  }

let project_of (project : Project.t) : project =
  {
    id = Project_id.to_int64 project.id;
    team_id = Team_id.to_int64 project.team_id;
    slug = Project_slug.to_string project.slug;
    name = project.name;
    description = project.description;
    created_by = User_id.to_int64 project.created_by;
    created_at = project.created_at;
    archived_at = project.archived_at;
  }

let project_member_of (member : Project_member.t) : project_member =
  {
    user_id = User_id.to_int64 member.user_id;
    role = Team_role.to_string member.role;
    created_at = member.created_at;
  }

let user_summary_of (user : User_summary.t) : user_summary =
  {
    id = User_id.to_int64 user.id;
    username = Username.to_string user.username;
    image = user.image;
  }

let project_tag_of (tag : Project_tag.t) : project_tag =
  {
    name = Tag_name.to_string tag.name;
    display_name = tag.display_name;
    color = tag.color;
    protected = tag.protected;
    position = tag.position;
  }

let me_of ~user_id ~username ~email (view : Workspace_service.me) : me =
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
            : me_team))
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
            : me_project))
        view.projects;
  }

let create_team_body =
  Api_codec.Request.make ~schema:create_team_request_openapi_schema
    ~decode:create_team_request_of_yojson ~validate:validate_create_team

let update_team_body =
  Api_codec.Request.make ~schema:update_team_request_openapi_schema
    ~decode:update_team_request_of_yojson ~validate:validate_update_team

let member_body =
  Api_codec.Request.make ~schema:member_request_openapi_schema
    ~decode:member_request_of_yojson ~validate:validate_member

let create_project_body =
  Api_codec.Request.make ~schema:create_project_request_openapi_schema
    ~decode:create_project_request_of_yojson ~validate:validate_create_project

let update_project_body =
  Api_codec.Request.make ~schema:update_project_request_openapi_schema
    ~decode:update_project_request_of_yojson ~validate:validate_update_project

let tag_body =
  Api_codec.Request.make ~schema:tag_request_openapi_schema
    ~decode:tag_request_of_yojson ~validate:validate_tag

let team_codec =
  Api_codec.Response.make ~schema:team_openapi_schema ~encode:team_to_yojson
  |> Api_codec.Response.contramap team_of

let team_list_codec =
  Api_codec.Response.(wrap ~key:"teams" ~component:"TeamListResponse" (list team_codec))

let team_member_codec =
  Api_codec.Response.make ~schema:team_member_openapi_schema
    ~encode:team_member_to_yojson
  |> Api_codec.Response.contramap team_member_of

let team_member_list_codec =
  Api_codec.Response.(
    wrap ~key:"members" ~component:"TeamMemberListResponse" (list team_member_codec))

let project_codec =
  Api_codec.Response.make ~schema:project_openapi_schema ~encode:project_to_yojson
  |> Api_codec.Response.contramap project_of

let project_list_codec =
  Api_codec.Response.(
    wrap ~key:"projects" ~component:"ProjectListResponse" (list project_codec))

let project_member_codec =
  Api_codec.Response.make ~schema:project_member_openapi_schema
    ~encode:project_member_to_yojson
  |> Api_codec.Response.contramap project_member_of

let project_member_list_codec =
  Api_codec.Response.(
    wrap ~key:"members" ~component:"ProjectMemberListResponse"
      (list project_member_codec))

let user_summary_codec =
  Api_codec.Response.make ~schema:user_summary_openapi_schema
    ~encode:user_summary_to_yojson
  |> Api_codec.Response.contramap user_summary_of

let user_directory_codec =
  Api_codec.Response.(
    wrap ~key:"users" ~component:"UserDirectory" (list user_summary_codec))

let project_tag_codec =
  Api_codec.Response.make ~schema:project_tag_openapi_schema
    ~encode:project_tag_to_yojson
  |> Api_codec.Response.contramap project_tag_of

let project_tag_list_codec =
  Api_codec.Response.(
    wrap ~key:"tags" ~component:"ProjectTagListResponse" (list project_tag_codec))

let me_codec = Api_codec.Response.make ~schema:me_openapi_schema ~encode:me_to_yojson
