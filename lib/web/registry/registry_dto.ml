(* Wire types, validation, and codecs for the registry feature. Entries hold config,
   template, or prompt content; versions are immutable snapshots; tags are free-form
   labels that point at a version. *)

type entry = {
  id : Id.t; [@openapi.brand "EntryId"]
  project_id : Id.t; [@key "projectId"] [@openapi.brand "ProjectId"]
  kind : string; [@openapi.enum "config,template,prompt"]
  name : string;
  description : string option;
  visibility : string; [@openapi.enum "project,private"]
  status : string; [@openapi.enum "active,archived"]
  archived_at : Timestamp.t option; [@key "archivedAt"] [@default None]
  created_by : Id.t; [@key "createdBy"] [@openapi.brand "UserId"]
  created_at : Timestamp.t; [@key "createdAt"]
  updated_at : Timestamp.t; [@key "updatedAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryEntry"]

type version_summary = {
  number : int;
  format : string; [@openapi.enum "text,json,yaml,markdown"]
  content_hash : string; [@key "contentHash"]
  message : string option;
  author_id : Id.t; [@key "authorId"] [@openapi.brand "UserId"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryVersionSummary"]

type version = {
  number : int;
  content : string;
  format : string; [@openapi.enum "text,json,yaml,markdown"]
  content_hash : string; [@key "contentHash"]
  message : string option;
  author_id : Id.t; [@key "authorId"] [@openapi.brand "UserId"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryVersion"]

type tag_assignment = {
  tag : string;
  version : int;
  assigned_by : Id.t; [@key "assignedBy"] [@openapi.brand "UserId"]
  assigned_at : Timestamp.t; [@key "assignedAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryTagAssignment"]

type entry_detail = {
  entry : entry;
  latest : version_summary option;
  tags : tag_assignment list;
  owners : Id.t list; [@openapi.brand "UserId"]
  watchers : Id.t list; [@openapi.brand "UserId"]
  starred : bool;
  comment_count : int; [@key "commentCount"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryEntryDetail"]

type save_response = {
  entry_id : Id.t; [@key "entryId"] [@openapi.brand "EntryId"]
  version : int;
  created : bool;
  content_hash : string; [@key "contentHash"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistrySaveResponse"]

type comment = {
  id : Id.t; [@openapi.brand "CommentId"]
  entry_id : Id.t; [@key "entryId"] [@openapi.brand "EntryId"]
  version_number : int option; [@key "version"] [@default None]
  parent_id : Id.t option;
      [@key "parentId"] [@default None] [@openapi.brand "CommentId"]
  author_id : Id.t; [@key "authorId"] [@openapi.brand "UserId"]
  body : string;
  created_at : Timestamp.t; [@key "createdAt"]
  edited_at : Timestamp.t option; [@key "editedAt"] [@default None]
  resolved_at : Timestamp.t option; [@key "resolvedAt"] [@default None]
  resolved_by : Id.t option;
      [@key "resolvedBy"] [@default None] [@openapi.brand "UserId"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryComment"]

type activity = {
  id : Id.t; [@openapi.brand "ActivityId"]
  project_id : Id.t; [@key "projectId"] [@openapi.brand "ProjectId"]
  entry_id : Id.t option; [@key "entryId"] [@default None] [@openapi.brand "EntryId"]
  actor_id : Id.t option; [@key "actorId"] [@default None] [@openapi.brand "UserId"]
  verb : string;
  summary : string;
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving to_yojson, openapi_schema, response_codec]
[@@openapi.component "RegistryActivity"]

type create_request = {
  kind : string; [@openapi.enum "config,template,prompt"]
  name : string;
  content : string;
  format : string; [@default "text"] [@openapi.enum "text,json,yaml,markdown"]
  description : string option; [@default None]
  message : string option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "CreateRegistryEntryRequest"]

type save_request = {
  content : string;
  format : string; [@default "text"] [@openapi.enum "text,json,yaml,markdown"]
  message : string option; [@default None]
  base_version : int option; [@key "baseVersion"] [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "SaveRegistryVersionRequest"]

type create_comment_request = {
  body : string;
  version : int option; [@default None]
  parent_id : Id.t option; [@key "parentId"] [@default None] [@openapi.brand "CommentId"]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "CreateRegistryCommentRequest"]

type update_comment_request = { body : string }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "UpdateRegistryCommentRequest"]

type update_request = {
  description : string option; [@default None]
  visibility : string option; [@default None] [@openapi.enum "project,private"]
  status : string option; [@default None] [@openapi.enum "active,archived"]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "UpdateRegistryEntryRequest"]

type assign_request = { version : int }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "AssignRegistryTagRequest"]

let validate_optional_text field value =
  Validation.optional
    (Validation.string ~field [ (Validation.maximum_length 4096, "is too long") ])
    value

let validate_create (request : create_request) =
  let open Result.Syntax in
  let+ kind = Validation.parsed ~field:"kind" Entry_kind.of_string request.kind
  and+ name = Validation.parsed ~field:"name" Entry_name.parse request.name
  and+ content = Validation.parsed ~field:"content" Entry_content.parse request.content
  and+ format = Validation.parsed ~field:"format" Entry_format.of_string request.format
  and+ description = validate_optional_text "description" request.description
  and+ message = validate_optional_text "message" request.message in
  ({ kind; name; content; format; message; description } : Entry_service.create_input)

let validate_save (request : save_request) =
  let open Result.Syntax in
  let+ content = Validation.parsed ~field:"content" Entry_content.parse request.content
  and+ format = Validation.parsed ~field:"format" Entry_format.of_string request.format
  and+ message = validate_optional_text "message" request.message in
  ({ content; format; message; base_version = request.base_version }
    : Entry_service.save_input)

let validate_update (request : update_request) =
  let open Result.Syntax in
  let+ description = validate_optional_text "description" request.description
  and+ visibility =
    Validation.optional_parsed ~field:"visibility" Entry_visibility.of_string
      request.visibility
  and+ status =
    Validation.optional_parsed ~field:"status" Entry_status.of_string request.status
  in
  ({ description; visibility; status } : Entry_service.metadata_input)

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
  let open Result.Syntax in
  let+ body = validate_body request.body
  and+ version_number =
    Validation.optional_parsed ~field:"version"
      (fun value ->
        if value < 1 then Error "must be greater than or equal to 1" else Ok value)
      request.version
  in
  ({ body; version_number; parent_id = request.parent_id } : create_comment_input)

let validate_update_comment (request : update_comment_request) =
  let open Result.Syntax in
  let+ body = validate_body request.body in
  ({ body } : update_comment_input)

let validate_assign (request : assign_request) =
  if request.version < 1 then
    Validation.invalid "version" "must be greater than or equal to 1"
  else Ok request.version

let create_body = create_request_codec ~validate:validate_create
let save_body = save_request_codec ~validate:validate_save
let update_body = update_request_codec ~validate:validate_update
let create_comment_body = create_comment_request_codec ~validate:validate_create_comment
let update_comment_body = update_comment_request_codec ~validate:validate_update_comment
let assign_body = assign_request_codec ~validate:validate_assign

let entry_of (entry : Entry.t) : entry =
  {
    id = Entry_id.to_int64 entry.id;
    project_id = Project_id.to_int64 entry.project_id;
    kind = Entry_kind.to_string entry.kind;
    name = Entry_name.to_string entry.name;
    description = entry.description;
    visibility = Entry_visibility.to_string entry.visibility;
    status = Entry_status.to_string entry.status;
    archived_at = entry.archived_at;
    created_by = User_id.to_int64 entry.created_by;
    created_at = entry.created_at;
    updated_at = entry.updated_at;
  }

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

let entry_detail_of (view : Entry_service.view) : entry_detail =
  {
    entry = entry_of view.entry;
    latest = Option.map version_summary_of view.latest;
    tags = List.map tag_assignment_of view.tags;
    owners = List.map User_id.to_int64 view.owners;
    watchers = List.map User_id.to_int64 view.watchers;
    starred = view.starred;
    comment_count = view.comment_count;
  }

let save_response_of (result : Entry_service.save_result) : save_response =
  {
    entry_id = Entry_id.to_int64 result.version.entry_id;
    version = result.version.number;
    created = result.created;
    content_hash = Entry_content.hash result.version.content;
    created_at = result.version.created_at;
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

let entry_codec = Api_codec.Response.contramap entry_of entry_response

let entry_list_codec =
  Api_codec.Response.(
    wrap ~key:"entries" ~component:"RegistryEntryListResponse" (list entry_codec))

let entry_detail_codec =
  Api_codec.Response.contramap entry_detail_of entry_detail_response

let version_summary_codec =
  Api_codec.Response.contramap version_summary_of version_summary_response

let version_codec = Api_codec.Response.contramap version_of version_response

let version_list_codec =
  Api_codec.Response.(
    wrap ~key:"versions" ~component:"RegistryVersionListResponse"
      (list version_summary_codec))

let save_response_codec =
  Api_codec.Response.contramap save_response_of save_response_response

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
