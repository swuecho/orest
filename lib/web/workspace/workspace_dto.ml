(* Wire types, validation, and codecs for teams, projects, membership, and the tag
   catalogue. Validation is pure; authorization lives in the workspace service. *)

type team = {
  id : Id.t; [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  is_personal : bool; [@key "isPersonal"]
  created_by : Id.t; [@key "createdBy"] [@openapi.brand "UserId"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "Team"]

type team_member = {
  user_id : Id.t; [@key "userId"] [@openapi.brand "UserId"]
  role : string; [@openapi.enum "owner,admin,member,viewer"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "TeamMember"]

type project = {
  id : Id.t; [@openapi.brand "ProjectId"]
  team_id : Id.t; [@key "teamId"] [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  description : string option;
  created_by : Id.t; [@key "createdBy"] [@openapi.brand "UserId"]
  created_at : Timestamp.t; [@key "createdAt"]
  archived_at : Timestamp.t option; [@key "archivedAt"] [@default None]
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "Project"]

type project_member = {
  user_id : Id.t; [@key "userId"] [@openapi.brand "UserId"]
  role : string; [@openapi.enum "owner,admin,member,viewer"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "ProjectMember"]

type user_summary = {
  id : Id.t; [@openapi.brand "UserId"]
  username : string;
  image : string option; [@default None]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "UserSummary"]

type project_tag = {
  name : string;
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool;
  position : int;
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "ProjectTag"]

type me_team = {
  id : Id.t; [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  role : string; [@openapi.enum "owner,admin,member,viewer"]
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "MeTeam"]

type me_project = {
  id : Id.t; [@openapi.brand "ProjectId"]
  team_id : Id.t; [@key "teamId"] [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  role : string option; [@openapi.enum "owner,admin,member,viewer"]
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "MeProject"]

type me = {
  id : Id.t; [@openapi.brand "UserId"]
  username : string;
  email : string;
  teams : me_team list;
  projects : me_project list;
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "Me"]

type create_team_request = { slug : string; name : string }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "CreateTeamRequest"]

type update_team_request = { name : string }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "UpdateTeamRequest"]

type member_request = { role : string [@openapi.enum "owner,admin,member,viewer"] }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "MemberRequest"]

type create_project_request = {
  slug : string;
  name : string;
  description : string option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "CreateProjectRequest"]

type update_project_request = {
  name : string;
  description : string option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "UpdateProjectRequest"]

type tag_request = {
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool option; [@default None]
  position : int option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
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

let create_team_body = create_team_request_codec ~validate:validate_create_team
let update_team_body = update_team_request_codec ~validate:validate_update_team
let member_body = member_request_codec ~validate:validate_member
let create_project_body = create_project_request_codec ~validate:validate_create_project
let update_project_body = update_project_request_codec ~validate:validate_update_project
let tag_body = tag_request_codec ~validate:validate_tag
let team_codec = Api_codec.Response.contramap team_of team_response

let team_list_codec =
  Api_codec.Response.(wrap ~key:"teams" ~component:"TeamListResponse" (list team_codec))

let team_member_codec = Api_codec.Response.contramap team_member_of team_member_response

let team_member_list_codec =
  Api_codec.Response.(
    wrap ~key:"members" ~component:"TeamMemberListResponse" (list team_member_codec))

let project_codec = Api_codec.Response.contramap project_of project_response

let project_list_codec =
  Api_codec.Response.(
    wrap ~key:"projects" ~component:"ProjectListResponse" (list project_codec))

let project_member_codec =
  Api_codec.Response.contramap project_member_of project_member_response

let project_member_list_codec =
  Api_codec.Response.(
    wrap ~key:"members" ~component:"ProjectMemberListResponse"
      (list project_member_codec))

let user_summary_codec =
  Api_codec.Response.contramap user_summary_of user_summary_response

let user_directory_codec =
  Api_codec.Response.(
    wrap ~key:"users" ~component:"UserDirectory" (list user_summary_codec))

let project_tag_codec = Api_codec.Response.contramap project_tag_of project_tag_response

let project_tag_list_codec =
  Api_codec.Response.(
    wrap ~key:"tags" ~component:"ProjectTagListResponse" (list project_tag_codec))

let me_codec = me_response
