(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Every route is project-scoped:
   /api/projects/:project/entries… *)

type authentication = User_id.t Authentication.policy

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

let starred_by_of params actor =
  match params.starred with Some true -> Some actor | Some false | None -> None

let filter_of ~starred_by project_id (params : list_params) : Entry_filter.t =
  {
    Entry_filter.project_id;
    kind = params.kind;
    tag = params.tag;
    status = params.status;
    starred_by;
    query = params.query;
    pagination = params.pagination;
  }

let endpoints ~(auth : authentication) (service : Entry_service.t) =
  let tags = [ "Registry" ] in
  let p_list project params actor () =
    Entry_service.list service ~actor
      (filter_of ~starred_by:(starred_by_of params actor) project params)
  in
  let p_create project actor body =
    Entry_service.create service ~actor ~project_id:project body
  in
  let p_get project id actor () =
    Entry_service.get service ~actor ~project_id:project id
  in
  let p_update project id actor body =
    Entry_service.update_metadata service ~actor ~project_id:project id body
  in
  let p_delete project id actor () =
    Entry_service.delete service ~actor ~project_id:project id
  in
  let p_list_versions project id actor () =
    Entry_service.list_versions service ~actor ~project_id:project id
  in
  let p_get_version project id number actor () =
    Entry_service.get_version service ~actor ~project_id:project id number
  in
  let p_save project id actor body =
    Entry_service.save service ~actor ~project_id:project id body
  in
  let p_resolve project id tag actor () =
    Entry_service.resolve service ~actor ~project_id:project id tag
  in
  (* A membership change answers with the entry it changed, so the client needs no
     second request. *)
  let and_get project id actor change =
    let open App_effect.Syntax in
    let* () = change in
    Entry_service.get service ~actor ~project_id:project id
  in
  let p_assign project id tag actor body =
    and_get project id actor
      (Entry_service.assign service ~actor ~project_id:project id tag body)
  in
  let p_unassign project id tag actor () =
    and_get project id actor
      (Entry_service.unassign service ~actor ~project_id:project id tag)
  in
  let p_list_activity project page actor () =
    Entry_service.list_activity service ~actor ~project_id:project None page
  in
  let p_entry_activity project id page actor () =
    Entry_service.list_activity service ~actor ~project_id:project (Some id) page
  in
  let p_list_comments project id actor () =
    Entry_service.list_comments service ~actor ~project_id:project id
  in
  let p_create_comment project id actor (body : Registry_dto.create_comment_input) =
    Entry_service.create_comment service ~actor ~project_id:project id ~body:body.body
      ~version_number:body.version_number ~parent_id:body.parent_id
  in
  let p_update_comment project comment actor (body : Registry_dto.update_comment_input)
      =
    Entry_service.update_comment service ~actor ~project_id:project ~comment_id:comment
      ~body:body.body
  in
  let p_delete_comment project comment actor () =
    Entry_service.delete_comment service ~actor ~project_id:project ~comment_id:comment
  in
  let set_comment_resolved resolved project comment actor () =
    Entry_service.set_comment_resolved service ~actor ~project_id:project
      ~comment_id:comment ~resolved
  in
  let p_resolve_comment = set_comment_resolved true in
  let p_unresolve_comment = set_comment_resolved false in
  let p_add_owner project id user actor () =
    and_get project id actor
      (Entry_service.add_owner service ~actor ~project_id:project id user)
  in
  let p_remove_owner project id user actor () =
    and_get project id actor
      (Entry_service.remove_owner service ~actor ~project_id:project id user)
  in
  let p_watch project id actor () =
    and_get project id actor (Entry_service.watch service ~actor ~project_id:project id)
  in
  let p_unwatch project id actor () =
    and_get project id actor
      (Entry_service.unwatch service ~actor ~project_id:project id)
  in
  let p_star project id actor () =
    and_get project id actor (Entry_service.star service ~actor ~project_id:project id)
  in
  let p_unstar project id actor () =
    and_get project id actor
      (Entry_service.unstar service ~actor ~project_id:project id)
  in
  let entry_response ?status description =
    Response.json ?status ~description Registry_dto.entry_codec
  in
  let entry_detail_response ?status description =
    Response.json ?status ~description Registry_dto.entry_detail_codec
  in
  let scoped =
    [
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Registry entries"
                Registry_dto.entry_list_codec)
           ~summary:"List entries" ~operation_id:"listProjectRegistryEntries"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /? list_request)))
        p_list;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Registry_dto.create_body
           ~response:(entry_detail_response ~status:`Created "Created entry")
           ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries")))
        p_create;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:(entry_detail_response "Entry")
           ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id)))
        p_get;
      Endpoint.implement ~auth
        (Spec.patch ~tags ~body:Registry_dto.update_body
           ~response:(entry_response "Updated entry")
           ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id)))
        p_update;
      Endpoint.implement ~auth
        (Spec.delete ~tags ~response:(Response.no_content ()) ~summary:"Delete an entry"
           ~operation_id:"deleteProjectRegistryEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id)))
        p_delete;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Versions" Registry_dto.version_list_codec)
           ~summary:"List versions" ~operation_id:"listProjectRegistryVersions"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "versions")))
        p_list_versions;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Registry_dto.save_body
           ~response:
             (Response.json ~description:"Saved version"
                Registry_dto.save_response_codec)
           ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "versions")))
        p_save;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:(Response.json ~description:"Version" Registry_dto.version_codec)
           ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "versions" /: version_number)))
        p_get_version;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Resolved version" Registry_dto.version_codec)
           ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "resolve" /? resolve_request)))
        p_resolve;
      Endpoint.implement ~auth
        (Spec.put ~tags ~body:Registry_dto.assign_body
           ~response:(entry_detail_response "Assigned tag")
           ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "tags" /: tag_name)))
        p_assign;
      Endpoint.implement ~auth
        (Spec.delete ~tags
           ~response:(entry_detail_response "Unassigned tag")
           ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "tags" /: tag_name)))
        p_unassign;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Activity" Registry_dto.activity_list_codec)
           ~summary:"Project activity" ~operation_id:"listProjectActivity"
           ~security:(Authentication.security auth)
           (project Route.(root / "activity" /? activity_request)))
        p_list_activity;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Activity" Registry_dto.activity_list_codec)
           ~summary:"Entry activity" ~operation_id:"listEntryActivity"
           ~security:(Authentication.security auth)
           (project
              Route.(root / "entries" /: entry_id / "activity" /? activity_request)))
        p_entry_activity;
      Endpoint.implement ~auth
        (Spec.get ~tags
           ~response:
             (Response.json ~description:"Comments" Registry_dto.comment_list_codec)
           ~summary:"List comments" ~operation_id:"listEntryComments"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "comments")))
        p_list_comments;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Registry_dto.create_comment_body
           ~response:
             (Response.json ~status:`Created ~description:"Created comment"
                Registry_dto.comment_codec)
           ~summary:"Create a comment" ~operation_id:"createEntryComment"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "comments")))
        p_create_comment;
      Endpoint.implement ~auth
        (Spec.patch ~tags ~body:Registry_dto.update_comment_body
           ~response:
             (Response.json ~description:"Updated comment" Registry_dto.comment_codec)
           ~summary:"Update a comment" ~operation_id:"updateEntryComment"
           ~security:(Authentication.security auth)
           (project Route.(root / "comments" /: comment_id)))
        p_update_comment;
      Endpoint.implement ~auth
        (Spec.delete ~tags ~response:(Response.no_content ())
           ~summary:"Delete a comment" ~operation_id:"deleteEntryComment"
           ~security:(Authentication.security auth)
           (project Route.(root / "comments" /: comment_id)))
        p_delete_comment;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Api_codec.Request.no_body
           ~response:
             (Response.json ~description:"Resolved comment" Registry_dto.comment_codec)
           ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment"
           ~security:(Authentication.security auth)
           (project Route.(root / "comments" /: comment_id / "resolve")))
        p_resolve_comment;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Api_codec.Request.no_body
           ~response:
             (Response.json ~description:"Unresolved comment" Registry_dto.comment_codec)
           ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment"
           ~security:(Authentication.security auth)
           (project Route.(root / "comments" /: comment_id / "unresolve")))
        p_unresolve_comment;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Api_codec.Request.no_body
           ~response:(entry_detail_response "Added owner")
           ~summary:"Add an owner" ~operation_id:"addEntryOwner"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "owners" /: owner_id)))
        p_add_owner;
      Endpoint.implement ~auth
        (Spec.delete ~tags
           ~response:(entry_detail_response "Removed owner")
           ~summary:"Remove an owner" ~operation_id:"removeEntryOwner"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "owners" /: owner_id)))
        p_remove_owner;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Api_codec.Request.no_body
           ~response:(entry_detail_response "Watching")
           ~summary:"Watch an entry" ~operation_id:"watchEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "watch")))
        p_watch;
      Endpoint.implement ~auth
        (Spec.delete ~tags
           ~response:(entry_detail_response "Not watching")
           ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "watch")))
        p_unwatch;
      Endpoint.implement ~auth
        (Spec.post ~tags ~body:Api_codec.Request.no_body
           ~response:(entry_detail_response "Starred")
           ~summary:"Star an entry" ~operation_id:"starEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "star")))
        p_star;
      Endpoint.implement ~auth
        (Spec.delete ~tags
           ~response:(entry_detail_response "Unstarred")
           ~summary:"Unstar an entry" ~operation_id:"unstarEntry"
           ~security:(Authentication.security auth)
           (project Route.(root / "entries" /: entry_id / "star")))
        p_unstar;
    ]
  in
  scoped
