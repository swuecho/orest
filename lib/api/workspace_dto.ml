(* Wire types, validation, and codecs for teams, projects, membership, and the tag
   catalogue. Validation is pure; authorization lives in the workspace service. *)

type team_member = {
  user_id : Id.t; [@key "userId"] [@openapi.brand "UserId"]
  role : string; [@openapi.enum "owner,admin,member,viewer"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "TeamMember"]

type project_member = {
  user_id : Id.t; [@key "userId"] [@openapi.brand "UserId"]
  role : string; [@openapi.enum "owner,admin,member,viewer"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving yojson, openapi_schema, response_codec]
[@@openapi.component "ProjectMember"]

type project_tag = {
  name : string;
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool;
  position : int;
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "ProjectTag"]

type me_team = {
  id : Id.t; [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  role : string; [@openapi.enum "owner,admin,member,viewer"]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "MeTeam"]

type me_project = {
  id : Id.t; [@openapi.brand "ProjectId"]
  team_id : Id.t; [@key "teamId"] [@openapi.brand "TeamId"]
  slug : string;
  name : string;
  role : string option; [@openapi.enum "owner,admin,member,viewer"]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "MeProject"]

type me = {
  id : Id.t; [@openapi.brand "UserId"]
  username : string;
  email : string;
  teams : me_team list;
  projects : me_project list;
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "Me"]

type tag_request = {
  display_name : string option; [@key "displayName"] [@default None]
  color : string option; [@default None]
  protected : bool option; [@default None]
  position : int option; [@default None]
}
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "ProjectTagRequest"]

let validate_name ~field value =
  Validation.string ~field
    [
      (Validation.nonempty, "can't be blank");
      (Validation.maximum_length 120, "is too long");
    ]
    value

let validate_text ~field value =
  Validation.string ~field [ (Validation.maximum_length 4096, "is too long") ] value

let validate_optional_text field value =
  Validation.optional (validate_text ~field) value

(* The request bodies the handlers receive. [request_codec] generates each one's
   string-typed wire record, [<name>_wire], which is what the contract documents and a
   client sends; [@parse] and [@validate] convert it, field by field. *)
type create_team_input = {
  slug : Team_slug.t; [@parse Team_slug.parse]
  name : string; [@validate validate_name]
}
[@@deriving request_codec] [@@openapi.component "CreateTeamRequest"]

type update_team_input = { name : string [@validate validate_name] }
[@@deriving request_codec] [@@openapi.component "UpdateTeamRequest"]

type member_input = {
  role : Team_role.t;
      [@parse Team_role.of_string] [@openapi.enum "owner,admin,member,viewer"]
}
[@@deriving request_codec] [@@openapi.component "MemberRequest"]

type create_project_input = {
  slug : Project_slug.t; [@parse Project_slug.parse]
  name : string; [@validate validate_name]
  description : string option; [@validate validate_text] [@default None]
}
[@@deriving request_codec] [@@openapi.component "CreateProjectRequest"]

type update_project_input = {
  name : string; [@validate validate_name]
  description : string option; [@validate validate_text] [@default None]
}
[@@deriving request_codec] [@@openapi.component "UpdateProjectRequest"]

let validate_tag (request : tag_request) =
  let open Validation.Syntax in
  let+ display_name = validate_optional_text "displayName" request.display_name
  and+ color = validate_optional_text "color" request.color in
  ({
     display_name;
     color;
     protected = Option.value request.protected ~default:false;
     position = Option.value request.position ~default:0;
   }
    : Workspace_service.tag_input)

let team_member_of (member : Team_member.t) : team_member =
  {
    user_id = User_id.to_int64 member.user_id;
    role = Team_role.to_string member.role;
    created_at = member.created_at;
  }

let project_member_of (member : Project_member.t) : project_member =
  {
    user_id = User_id.to_int64 member.user_id;
    role = Team_role.to_string member.role;
    created_at = member.created_at;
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

let create_team_body = create_team_input_codec ~validate:Validation.valid
let update_team_body = update_team_input_codec ~validate:Validation.valid
let member_body = member_input_codec ~validate:Validation.valid
let create_project_body = create_project_input_codec ~validate:Validation.valid
let update_project_body = update_project_input_codec ~validate:Validation.valid
let tag_body = tag_request_codec ~validate:validate_tag

let team_codec =
  Api_codec.Response.make ~encode:Team.to_yojson ~decode:Team.of_yojson
    ~schema:Team.openapi_schema

let team_list_codec =
  Api_codec.Response.(wrap ~key:"teams" ~component:"TeamListResponse" (list team_codec))

let team_member_codec = Api_codec.Response.contramap team_member_of team_member_response

let team_member_list_codec =
  Api_codec.Response.(
    wrap ~key:"members" ~component:"TeamMemberListResponse" (list team_member_codec))

let project_codec =
  Api_codec.Response.make ~encode:Project.to_yojson ~decode:Project.of_yojson
    ~schema:Project.openapi_schema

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
  Api_codec.Response.make ~encode:User_summary.to_yojson ~decode:User_summary.of_yojson
    ~schema:User_summary.openapi_schema

let user_directory_codec =
  Api_codec.Response.(
    wrap ~key:"users" ~component:"UserDirectory" (list user_summary_codec))

let project_tag_codec = Api_codec.Response.contramap project_tag_of project_tag_response

let project_tag_list_codec =
  Api_codec.Response.(
    wrap ~key:"tags" ~component:"ProjectTagListResponse" (list project_tag_codec))

let me_codec = me_response
