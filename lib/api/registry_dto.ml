(* Wire types, validation, and codecs for the registry feature. Entries hold config,
   template, or prompt content; versions are immutable snapshots; tags are free-form
   labels that point at a version. *)

type version_summary = {
  number : int;
  format : string; [@openapi.enum "text,json,yaml,markdown"]
  content_hash : string;
  message : string option;
  author_id : Id.t; [@openapi.brand "UserId"]
  created_at : Timestamp.t;
}
[@@deriving response_codec]
[@@openapi.component "RegistryVersionSummary"]
[@@openapi.rename_all "camelCase"]

type version = {
  number : int;
  content : string;
  format : string; [@openapi.enum "text,json,yaml,markdown"]
  content_hash : string;
  message : string option;
  author_id : Id.t; [@openapi.brand "UserId"]
  created_at : Timestamp.t;
}
[@@deriving response_codec]
[@@openapi.component "RegistryVersion"]
[@@openapi.rename_all "camelCase"]

type tag_assignment = {
  tag : string;
  version : int;
  assigned_by : Id.t; [@openapi.brand "UserId"]
  assigned_at : Timestamp.t;
}
[@@deriving response_codec]
[@@openapi.component "RegistryTagAssignment"]
[@@openapi.rename_all "camelCase"]

type entry_detail = {
  entry : Entry.t;
  latest : version_summary option;
  tags : tag_assignment list;
  owners : Id.t list; [@openapi.brand "UserId"]
  watchers : Id.t list; [@openapi.brand "UserId"]
  starred : bool;
  comment_count : int;
}
[@@deriving response_codec]
[@@openapi.component "RegistryEntryDetail"]
[@@openapi.rename_all "camelCase"]

type save_response = {
  entry_id : Id.t; [@openapi.brand "EntryId"]
  version : int;
  created : bool;
  content_hash : string;
  created_at : Timestamp.t;
}
[@@deriving response_codec]
[@@openapi.component "RegistrySaveResponse"]
[@@openapi.rename_all "camelCase"]

type comment = {
  id : Id.t; [@openapi.brand "CommentId"]
  entry_id : Id.t; [@openapi.brand "EntryId"]
  version_number : int option; [@key "version"] [@default None]
  parent_id : Id.t option; [@default None] [@openapi.brand "CommentId"]
  author_id : Id.t; [@openapi.brand "UserId"]
  body : string;
  created_at : Timestamp.t;
  edited_at : Timestamp.t option; [@default None]
  resolved_at : Timestamp.t option; [@default None]
  resolved_by : Id.t option; [@default None] [@openapi.brand "UserId"]
}
[@@deriving response_codec]
[@@openapi.component "RegistryComment"]
[@@openapi.rename_all "camelCase"]

type activity = {
  id : Id.t; [@openapi.brand "ActivityId"]
  project_id : Id.t; [@openapi.brand "ProjectId"]
  entry_id : Id.t option; [@default None] [@openapi.brand "EntryId"]
  actor_id : Id.t option; [@default None] [@openapi.brand "UserId"]
  verb : string;
  summary : string;
  created_at : Timestamp.t;
}
[@@deriving response_codec]
[@@openapi.component "RegistryActivity"]
[@@openapi.rename_all "camelCase"]

type create_request = {
  kind : string; [@openapi.enum "config,template,prompt"]
  name : string;
  content : string;
  format : string; [@default "text"] [@openapi.enum "text,json,yaml,markdown"]
  description : string option; [@default None]
  message : string option; [@default None]
}
[@@deriving request_codec] [@@openapi.component "CreateRegistryEntryRequest"]

type save_request = {
  content : string;
  format : string; [@default "text"] [@openapi.enum "text,json,yaml,markdown"]
  message : string option; [@default None]
  base_version : int option; [@default None]
}
[@@deriving request_codec]
[@@openapi.component "SaveRegistryVersionRequest"]
[@@openapi.rename_all "camelCase"]

type create_comment_request = {
  body : string;
  version : int option; [@default None]
  parent_id : Id.t option; [@default None] [@openapi.brand "CommentId"]
}
[@@deriving request_codec]
[@@openapi.component "CreateRegistryCommentRequest"]
[@@openapi.rename_all "camelCase"]

type update_comment_request = { body : string }
[@@deriving request_codec] [@@openapi.component "UpdateRegistryCommentRequest"]

type update_request = {
  description : string option; [@default None]
  visibility : string option; [@default None] [@openapi.enum "project,private"]
  status : string option; [@default None] [@openapi.enum "active,archived"]
}
[@@deriving request_codec] [@@openapi.component "UpdateRegistryEntryRequest"]

type assign_request = { version : int }
[@@deriving request_codec] [@@openapi.component "AssignRegistryTagRequest"]

let validate_optional_text field value =
  Validation.optional
    (Validation.string ~field [ (Validation.maximum_length 4096, "is too long") ])
    value

type create_comment_input = {
  body : string;
  version_number : int option;
  parent_id : int64 option;
}

type update_comment_input = { body : string }

let validate_body value =
  Validation.string ~field:"body"
    [
      (Validation.nonempty, "can't be blank");
      (Validation.maximum_length 8000, "is too long");
    ]
    value

let validate_create_comment (request : create_comment_request) =
  let open Validation.Syntax in
  let+ body = validate_body request.body
  and+ version_number =
    Validation.optional_parsed ~field:"version"
      (fun value ->
        if value < 1 then Error "must be greater than or equal to 1" else Ok value)
      request.version
  in
  ({ body; version_number; parent_id = request.parent_id } : create_comment_input)

let validate_update_comment (request : update_comment_request) =
  let open Validation.Syntax in
  let+ body = validate_body request.body in
  ({ body } : update_comment_input)

let validate_assign (request : assign_request) =
  if request.version < 1 then
    Validation.invalid "version" "must be greater than or equal to 1"
  else Ok request.version

let create_body = create_request_codec
let save_body = save_request_codec
let update_body = update_request_codec

let create_comment_body =
  create_comment_request_codec |> Api_codec.Request.and_then validate_create_comment

let update_comment_body =
  update_comment_request_codec |> Api_codec.Request.and_then validate_update_comment

let assign_body = assign_request_codec |> Api_codec.Request.and_then validate_assign

let version_summary_of (version : Entry_version.t) : version_summary =
  {
    number = version.number;
    format = Entry_format.to_string version.format;
    content_hash = Entry_content.hash version.content;
    message = version.message;
    author_id = User_id.to_int64 version.author_id;
    created_at = version.created_at;
  }

let version_of (version : Entry_version.t) : version =
  {
    number = version.number;
    content = Entry_content.to_string version.content;
    format = Entry_format.to_string version.format;
    content_hash = Entry_content.hash version.content;
    message = version.message;
    author_id = User_id.to_int64 version.author_id;
    created_at = version.created_at;
  }

let tag_assignment_of (assignment : Tag_assignment.t) : tag_assignment =
  {
    tag = Tag_name.to_string assignment.tag;
    version = assignment.version_number;
    assigned_by = User_id.to_int64 assignment.assigned_by;
    assigned_at = assignment.assigned_at;
  }

let comment_of (comment : Entry_comment.t) : comment =
  {
    id = comment.id;
    entry_id = Entry_id.to_int64 comment.entry_id;
    version_number = comment.version_number;
    parent_id = comment.parent_id;
    author_id = User_id.to_int64 comment.author_id;
    body = comment.body;
    created_at = comment.created_at;
    edited_at = comment.edited_at;
    resolved_at = comment.resolved_at;
    resolved_by = Option.map User_id.to_int64 comment.resolved_by;
  }

let activity_of (activity : Activity.t) : activity =
  {
    id = activity.id;
    project_id = Project_id.to_int64 activity.project_id;
    entry_id = Option.map Entry_id.to_int64 activity.entry_id;
    actor_id = Option.map User_id.to_int64 activity.actor_id;
    verb = activity.verb;
    summary = activity.summary;
    created_at = activity.created_at;
  }

let entry_codec =
  Api_codec.Response.make ~encode:Entry.to_yojson ~decode:Entry.of_yojson
    ~schema:Entry.openapi_schema

let entry_list_codec =
  Api_codec.Response.(
    wrap ~key:"entries" ~component:"RegistryEntryListResponse" (list entry_codec))

let entry_detail_codec = entry_detail_response

let version_summary_codec =
  Api_codec.Response.contramap version_summary_of version_summary_response

let version_codec = Api_codec.Response.contramap version_of version_response

let version_list_codec =
  Api_codec.Response.(
    wrap ~key:"versions" ~component:"RegistryVersionListResponse"
      (list version_summary_codec))

let save_response_codec = save_response_response
let activity_codec = Api_codec.Response.contramap activity_of activity_response
let comment_codec = Api_codec.Response.contramap comment_of comment_response

let comment_list_codec =
  Api_codec.Response.(
    wrap ~key:"comments" ~component:"RegistryCommentListResponse" (list comment_codec))

let activity_list_codec =
  Api_codec.Response.(
    wrap ~key:"activity" ~component:"RegistryActivityListResponse" (list activity_codec))

let tags_codec =
  Api_codec.Response.(
    wrap ~key:"tags" ~component:"RegistryTagListResponse" (list string))
  |> Api_codec.Response.contramap (List.map Tag_name.to_string)
