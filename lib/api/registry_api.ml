(* The registry feature's wire contract: one spec per operation, shared by the server,
   which implements them in [Registry_controller], and by tools and clients. Every route
   is project-scoped: /api/projects/:project/entries… *)

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier"
    (Scalar_codec.branded_id ~component:"EntryId" ~of_int64:Entry_id.of_int64
       ~to_int64:Entry_id.to_int64)

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    (Scalar_codec.branded_id ~component:"ProjectId" ~of_int64:Project_id.of_int64
       ~to_int64:Project_id.to_int64)

let version_number =
  Route.param ~name:"number" ~description:"Version number"
    Scalar_codec.(map Int32.to_int Int32.of_int int32)

let tag_codec = Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)
let tag_name = Route.param ~name:"tag" ~description:"Tag name" tag_codec

let comment_id =
  Route.param ~name:"comment" ~description:"Comment identifier"
    Scalar_codec.(brand ~component:"CommentId" id)

let owner_id =
  Route.param ~name:"user" ~description:"User identifier"
    (Scalar_codec.branded_id ~component:"UserId" ~of_int64:User_id.of_int64
       ~to_int64:User_id.to_int64)

(* A page of a listing, documented in terms of the [items] it lists. *)
let pagination ~items =
  let open Request_decoder.Syntax in
  let+ limit =
    Request_decoder.default Pagination.Limit.default
      (Request_decoder.optional_query ~name:"limit"
         ~description:(Printf.sprintf "Maximum number of %s (1-100)" items)
         Scalar_codec.(refine Pagination.Limit.of_int32 Pagination.Limit.to_int32 int32))
    |> Request_decoder.field Pagination.limit
  and+ offset =
    Request_decoder.default Pagination.Offset.zero
      (Request_decoder.optional_query ~name:"offset"
         ~description:(Printf.sprintf "Number of %s to skip" items)
         Scalar_codec.(
           refine Pagination.Offset.of_int32 Pagination.Offset.to_int32 int32))
    |> Request_decoder.field Pagination.offset
  in
  Pagination.make ~limit ~offset

let kind_codec = Scalar_codec.(refine Entry_kind.of_string Entry_kind.to_string string)

let status_codec =
  Scalar_codec.(refine Entry_status.of_string Entry_status.to_string string)

type list_params = {
  kind : Entry_kind.t option;
      [@codec kind_codec] [@openapi.description "Filter by kind"]
  tag : Tag_name.t option; [@codec tag_codec] [@openapi.description "Filter by tag"]
  status : Entry_status.t option;
      [@codec status_codec] [@openapi.description "Filter by status"]
  starred : bool option;
      [@openapi.description "Only entries the caller has starred (true)"]
  query : string option; [@key "q"] [@openapi.description "Filter by name"]
  pagination : Pagination.t; [@decoder pagination ~items:"entries"]
}
[@@deriving request_decoder]

let resolve_request =
  Request_decoder.optional_query ~name:"tag" ~description:"Tag to resolve" tag_codec

let activity_request = pagination ~items:"events"

module Project = Spec.Scope (struct
  include Spec.Defaults

  type 'a prefix = Project_id.t -> 'a

  let tags = [ "Registry" ]
  let security = Api_security.bearer.required
  let scope route = Route.scope Route.(root / "api" / "projects" /: project_id) route
end)

let entry_response ?status description =
  Response.json ?status ~description Registry_dto.entry_codec

let entry_detail_response ?status description =
  Response.json ?status ~description Registry_dto.entry_detail_codec

let list_project_registry_entries () =
  Project.get
    ~response:
      (Response.json ~description:"Registry entries" Registry_dto.entry_list_codec)
    ~summary:"List entries" ~operation_id:"listProjectRegistryEntries"
    Route.(root / "entries" /? list_params_decoder)

let create_project_registry_entry () =
  Project.post ~body:Registry_dto.create_body
    ~response:(entry_detail_response ~status:`Created "Created entry")
    ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry"
    Route.(root / "entries")

let get_project_registry_entry () =
  Project.get
    ~response:(entry_detail_response "Entry")
    ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
    Route.(root / "entries" /: entry_id)

let update_project_registry_entry () =
  Project.patch ~body:Registry_dto.update_body
    ~response:(entry_response "Updated entry")
    ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry"
    Route.(root / "entries" /: entry_id)

let delete_project_registry_entry () =
  Project.delete ~response:(Response.no_content ()) ~summary:"Delete an entry"
    ~operation_id:"deleteProjectRegistryEntry"
    Route.(root / "entries" /: entry_id)

let list_project_registry_versions () =
  Project.get
    ~response:(Response.json ~description:"Versions" Registry_dto.version_list_codec)
    ~summary:"List versions" ~operation_id:"listProjectRegistryVersions"
    Route.(root / "entries" /: entry_id / "versions")

let save_project_registry_version () =
  Project.post ~body:Registry_dto.save_body
    ~response:
      (Response.json ~description:"Saved version" Registry_dto.save_response_codec)
    ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion"
    Route.(root / "entries" /: entry_id / "versions")

let get_project_registry_version () =
  Project.get
    ~response:(Response.json ~description:"Version" Registry_dto.version_codec)
    ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion"
    Route.(root / "entries" /: entry_id / "versions" /: version_number)

let resolve_project_registry_entry () =
  Project.get
    ~response:(Response.json ~description:"Resolved version" Registry_dto.version_codec)
    ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry"
    Route.(root / "entries" /: entry_id / "resolve" /? resolve_request)

let assign_project_registry_tag () =
  Project.put ~body:Registry_dto.assign_body
    ~response:(entry_detail_response "Assigned tag")
    ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag"
    Route.(root / "entries" /: entry_id / "tags" /: tag_name)

let unassign_project_registry_tag () =
  Project.delete
    ~response:(entry_detail_response "Unassigned tag")
    ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag"
    Route.(root / "entries" /: entry_id / "tags" /: tag_name)

let list_project_activity () =
  Project.get
    ~response:(Response.json ~description:"Activity" Registry_dto.activity_list_codec)
    ~summary:"Project activity" ~operation_id:"listProjectActivity"
    Route.(root / "activity" /? activity_request)

let list_entry_activity () =
  Project.get
    ~response:(Response.json ~description:"Activity" Registry_dto.activity_list_codec)
    ~summary:"Entry activity" ~operation_id:"listEntryActivity"
    Route.(root / "entries" /: entry_id / "activity" /? activity_request)

let list_entry_comments () =
  Project.get
    ~response:(Response.json ~description:"Comments" Registry_dto.comment_list_codec)
    ~summary:"List comments" ~operation_id:"listEntryComments"
    Route.(root / "entries" /: entry_id / "comments")

let create_entry_comment () =
  Project.post ~body:Registry_dto.create_comment_body
    ~response:
      (Response.json ~status:`Created ~description:"Created comment"
         Registry_dto.comment_codec)
    ~summary:"Create a comment" ~operation_id:"createEntryComment"
    Route.(root / "entries" /: entry_id / "comments")

let update_entry_comment () =
  Project.patch ~body:Registry_dto.update_comment_body
    ~response:(Response.json ~description:"Updated comment" Registry_dto.comment_codec)
    ~summary:"Update a comment" ~operation_id:"updateEntryComment"
    Route.(root / "comments" /: comment_id)

let delete_entry_comment () =
  Project.delete ~response:(Response.no_content ()) ~summary:"Delete a comment"
    ~operation_id:"deleteEntryComment"
    Route.(root / "comments" /: comment_id)

let resolve_entry_comment () =
  Project.post ~body:Api_codec.Request.no_body
    ~response:(Response.json ~description:"Resolved comment" Registry_dto.comment_codec)
    ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment"
    Route.(root / "comments" /: comment_id / "resolve")

let unresolve_entry_comment () =
  Project.post ~body:Api_codec.Request.no_body
    ~response:
      (Response.json ~description:"Unresolved comment" Registry_dto.comment_codec)
    ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment"
    Route.(root / "comments" /: comment_id / "unresolve")

let add_entry_owner () =
  Project.post ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Added owner")
    ~summary:"Add an owner" ~operation_id:"addEntryOwner"
    Route.(root / "entries" /: entry_id / "owners" /: owner_id)

let remove_entry_owner () =
  Project.delete
    ~response:(entry_detail_response "Removed owner")
    ~summary:"Remove an owner" ~operation_id:"removeEntryOwner"
    Route.(root / "entries" /: entry_id / "owners" /: owner_id)

let watch_entry () =
  Project.post ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Watching")
    ~summary:"Watch an entry" ~operation_id:"watchEntry"
    Route.(root / "entries" /: entry_id / "watch")

let unwatch_entry () =
  Project.delete
    ~response:(entry_detail_response "Not watching")
    ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry"
    Route.(root / "entries" /: entry_id / "watch")

let star_entry () =
  Project.post ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Starred")
    ~summary:"Star an entry" ~operation_id:"starEntry"
    Route.(root / "entries" /: entry_id / "star")

let unstar_entry () =
  Project.delete
    ~response:(entry_detail_response "Unstarred")
    ~summary:"Unstar an entry" ~operation_id:"unstarEntry"
    Route.(root / "entries" /: entry_id / "star")
