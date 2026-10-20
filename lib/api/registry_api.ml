(* The registry feature's wire contract: one spec per operation, shared by the server,
   which implements them in [Registry_controller], and by tools and clients. Every route
   is project-scoped: /api/projects/:project/entries… *)

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier"
    Scalar_codec.(
      map Entry_id.of_int64 Entry_id.to_int64 (brand ~component:"EntryId" id))

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Scalar_codec.(
      map Project_id.of_int64 Project_id.to_int64 (brand ~component:"ProjectId" id))

let version_number =
  Route.param ~name:"number" ~description:"Version number"
    Scalar_codec.(map Int32.to_int Int32.of_int int32)

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)

let comment_id =
  Route.param ~name:"comment" ~description:"Comment identifier"
    Scalar_codec.(brand ~component:"CommentId" id)

let owner_id =
  Route.param ~name:"user" ~description:"User identifier"
    Scalar_codec.(map User_id.of_int64 User_id.to_int64 (brand ~component:"UserId" id))

type list_params = {
  kind : Entry_kind.t option;
  tag : Tag_name.t option;
  status : Entry_status.t option;
  starred : bool option;
  query : string option;
  pagination : Pagination.t;
}

let list_request =
  let open Request_decoder.Syntax in
  let+ kind =
    Request_decoder.optional_query ~name:"kind" ~description:"Filter by kind"
      Scalar_codec.(refine Entry_kind.of_string Entry_kind.to_string string)
    |> Request_decoder.field (fun (p : list_params) -> p.kind)
  and+ tag =
    Request_decoder.optional_query ~name:"tag" ~description:"Filter by tag"
      Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)
    |> Request_decoder.field (fun (p : list_params) -> p.tag)
  and+ status =
    Request_decoder.optional_query ~name:"status" ~description:"Filter by status"
      Scalar_codec.(refine Entry_status.of_string Entry_status.to_string string)
    |> Request_decoder.field (fun (p : list_params) -> p.status)
  and+ starred =
    Request_decoder.optional_query ~name:"starred"
      ~description:"Only entries the caller has starred (true)" Scalar_codec.bool
    |> Request_decoder.field (fun (p : list_params) -> p.starred)
  and+ query =
    Request_decoder.optional_query ~name:"q" ~description:"Filter by name"
      Scalar_codec.string
    |> Request_decoder.field (fun (p : list_params) -> p.query)
  and+ limit =
    Request_decoder.default Pagination.Limit.default
      (Request_decoder.optional_query ~name:"limit"
         ~description:"Maximum number of entries (1-100)"
         Scalar_codec.(refine Pagination.Limit.of_int32 Pagination.Limit.to_int32 int32))
    |> Request_decoder.field (fun (p : list_params) -> Pagination.limit p.pagination)
  and+ offset =
    Request_decoder.default Pagination.Offset.zero
      (Request_decoder.optional_query ~name:"offset"
         ~description:"Number of entries to skip"
         Scalar_codec.(
           refine Pagination.Offset.of_int32 Pagination.Offset.to_int32 int32))
    |> Request_decoder.field (fun (p : list_params) -> Pagination.offset p.pagination)
  in
  ({ kind; tag; status; starred; query; pagination = Pagination.make ~limit ~offset }
    : list_params)

let resolve_request =
  Request_decoder.optional_query ~name:"tag" ~description:"Tag to resolve"
    Scalar_codec.(refine Tag_name.parse Tag_name.to_string string)

let activity_request =
  let open Request_decoder.Syntax in
  let+ limit =
    Request_decoder.default Pagination.Limit.default
      (Request_decoder.optional_query ~name:"limit"
         ~description:"Maximum number of events (1-100)"
         Scalar_codec.(refine Pagination.Limit.of_int32 Pagination.Limit.to_int32 int32))
    |> Request_decoder.field Pagination.limit
  and+ offset =
    Request_decoder.default Pagination.Offset.zero
      (Request_decoder.optional_query ~name:"offset"
         ~description:"Number of events to skip"
         Scalar_codec.(
           refine Pagination.Offset.of_int32 Pagination.Offset.to_int32 int32))
    |> Request_decoder.field Pagination.offset
  in
  Pagination.make ~limit ~offset

(* Every registry route is project-scoped. Naming the prefix once keeps the
   [/api/projects/:project] segment out of every endpoint and turns its parameter into
   each handler's leading argument. A prefix is a function, not a value; {!Route.scope}
   documents why. *)
let project route = Route.scope Route.(root / "api" / "projects" /: project_id) route
let tags = [ "Registry" ]

let entry_response ?status description =
  Response.json ?status ~description Registry_dto.entry_codec

let entry_detail_response ?status description =
  Response.json ?status ~description Registry_dto.entry_detail_codec

let list_project_registry_entries () =
  Spec.get ~tags
    ~response:
      (Response.json ~description:"Registry entries" Registry_dto.entry_list_codec)
    ~summary:"List entries" ~operation_id:"listProjectRegistryEntries"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /? list_request))

let create_project_registry_entry () =
  Spec.post ~tags ~body:Registry_dto.create_body
    ~response:(entry_detail_response ~status:`Created "Created entry")
    ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries"))

let get_project_registry_entry () =
  Spec.get ~tags
    ~response:(entry_detail_response "Entry")
    ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id))

let update_project_registry_entry () =
  Spec.patch ~tags ~body:Registry_dto.update_body
    ~response:(entry_response "Updated entry")
    ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id))

let delete_project_registry_entry () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete an entry"
    ~operation_id:"deleteProjectRegistryEntry" ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id))

let list_project_registry_versions () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Versions" Registry_dto.version_list_codec)
    ~summary:"List versions" ~operation_id:"listProjectRegistryVersions"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "versions"))

let save_project_registry_version () =
  Spec.post ~tags ~body:Registry_dto.save_body
    ~response:
      (Response.json ~description:"Saved version" Registry_dto.save_response_codec)
    ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "versions"))

let get_project_registry_version () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Version" Registry_dto.version_codec)
    ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "versions" /: version_number))

let resolve_project_registry_entry () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Resolved version" Registry_dto.version_codec)
    ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "resolve" /? resolve_request))

let assign_project_registry_tag () =
  Spec.put ~tags ~body:Registry_dto.assign_body
    ~response:(entry_detail_response "Assigned tag")
    ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "tags" /: tag_name))

let unassign_project_registry_tag () =
  Spec.delete ~tags
    ~response:(entry_detail_response "Unassigned tag")
    ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "tags" /: tag_name))

let list_project_activity () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Activity" Registry_dto.activity_list_codec)
    ~summary:"Project activity" ~operation_id:"listProjectActivity"
    ~security:Api_security.bearer.required
    (project Route.(root / "activity" /? activity_request))

let list_entry_activity () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Activity" Registry_dto.activity_list_codec)
    ~summary:"Entry activity" ~operation_id:"listEntryActivity"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "activity" /? activity_request))

let list_entry_comments () =
  Spec.get ~tags
    ~response:(Response.json ~description:"Comments" Registry_dto.comment_list_codec)
    ~summary:"List comments" ~operation_id:"listEntryComments"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "comments"))

let create_entry_comment () =
  Spec.post ~tags ~body:Registry_dto.create_comment_body
    ~response:
      (Response.json ~status:`Created ~description:"Created comment"
         Registry_dto.comment_codec)
    ~summary:"Create a comment" ~operation_id:"createEntryComment"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "comments"))

let update_entry_comment () =
  Spec.patch ~tags ~body:Registry_dto.update_comment_body
    ~response:(Response.json ~description:"Updated comment" Registry_dto.comment_codec)
    ~summary:"Update a comment" ~operation_id:"updateEntryComment"
    ~security:Api_security.bearer.required
    (project Route.(root / "comments" /: comment_id))

let delete_entry_comment () =
  Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete a comment"
    ~operation_id:"deleteEntryComment" ~security:Api_security.bearer.required
    (project Route.(root / "comments" /: comment_id))

let resolve_entry_comment () =
  Spec.post ~tags ~body:Api_codec.Request.no_body
    ~response:(Response.json ~description:"Resolved comment" Registry_dto.comment_codec)
    ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment"
    ~security:Api_security.bearer.required
    (project Route.(root / "comments" /: comment_id / "resolve"))

let unresolve_entry_comment () =
  Spec.post ~tags ~body:Api_codec.Request.no_body
    ~response:
      (Response.json ~description:"Unresolved comment" Registry_dto.comment_codec)
    ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment"
    ~security:Api_security.bearer.required
    (project Route.(root / "comments" /: comment_id / "unresolve"))

let add_entry_owner () =
  Spec.post ~tags ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Added owner")
    ~summary:"Add an owner" ~operation_id:"addEntryOwner"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "owners" /: owner_id))

let remove_entry_owner () =
  Spec.delete ~tags
    ~response:(entry_detail_response "Removed owner")
    ~summary:"Remove an owner" ~operation_id:"removeEntryOwner"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "owners" /: owner_id))

let watch_entry () =
  Spec.post ~tags ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Watching")
    ~summary:"Watch an entry" ~operation_id:"watchEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "watch"))

let unwatch_entry () =
  Spec.delete ~tags
    ~response:(entry_detail_response "Not watching")
    ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "watch"))

let star_entry () =
  Spec.post ~tags ~body:Api_codec.Request.no_body
    ~response:(entry_detail_response "Starred")
    ~summary:"Star an entry" ~operation_id:"starEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "star"))

let unstar_entry () =
  Spec.delete ~tags
    ~response:(entry_detail_response "Unstarred")
    ~summary:"Unstar an entry" ~operation_id:"unstarEntry"
    ~security:Api_security.bearer.required
    (project Route.(root / "entries" /: entry_id / "star"))
