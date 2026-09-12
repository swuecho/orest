(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Project-scoped routes are canonical; the flat
   /api/registry routes are a deprecated alias that resolves the caller's default
   project. *)

type authentication = Realworld.user Authentication.scheme

let user_id (authenticated : Realworld.user Authentication.authenticated) =
  (Authentication.principal authenticated : Realworld.user).id

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier" Parameter.Codec.int64

let project_id =
  Route.param ~name:"project" ~description:"Project identifier" Parameter.Codec.int64

let version_number =
  Route.param ~name:"number" ~description:"Version number" Parameter.Codec.int32

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Parameter.Codec.(refine Tag_name.parse string)

let comment_id =
  Route.param ~name:"comment" ~description:"Comment identifier" Parameter.Codec.int64

let owner_id =
  Route.param ~name:"user" ~description:"User identifier" Parameter.Codec.int64

type list_params = {
  kind : Entry_kind.t option;
  tag : Tag_name.t option;
  status : Entry_status.t option;
  starred : string option;
  query : string option;
  pagination : Pagination.t;
}

let list_request =
  let open Request_decoder.Syntax in
  let+ kind =
    Request_decoder.optional_query ~name:"kind" ~description:"Filter by kind"
      Parameter.Codec.(refine Entry_kind.of_string string)
  and+ tag =
    Request_decoder.optional_query ~name:"tag" ~description:"Filter by tag"
      Parameter.Codec.(refine Tag_name.parse string)
  and+ status =
    Request_decoder.optional_query ~name:"status" ~description:"Filter by status"
      Parameter.Codec.(refine Entry_status.of_string string)
  and+ starred =
    Request_decoder.optional_query ~name:"starred"
      ~description:"Only entries the caller has starred (true)" Parameter.Codec.string
  and+ query =
    Request_decoder.optional_query ~name:"q" ~description:"Filter by name"
      Parameter.Codec.string
  and+ limit =
    Request_decoder.optional_query ~name:"limit"
      ~description:"Maximum number of entries (1-100)"
      Parameter.Codec.(refine Pagination.Limit.of_int32 int32)
  and+ offset =
    Request_decoder.optional_query ~name:"offset"
      ~description:"Number of entries to skip"
      Parameter.Codec.(refine Pagination.Offset.of_int32 int32)
  in
  ({
     kind;
     tag;
     status;
     starred;
     query;
     pagination =
       Pagination.make
         ~limit:(Option.value limit ~default:Pagination.Limit.default)
         ~offset:(Option.value offset ~default:Pagination.Offset.zero);
   }
    : list_params)

let resolve_request =
  Request_decoder.optional_query ~name:"tag" ~description:"Tag to resolve"
    Parameter.Codec.(refine Tag_name.parse string)

let activity_request =
  let open Request_decoder.Syntax in
  let+ limit =
    Request_decoder.optional_query ~name:"limit"
      ~description:"Maximum number of events (1-100)"
      Parameter.Codec.(refine Pagination.Limit.of_int32 int32)
  and+ offset =
    Request_decoder.optional_query ~name:"offset"
      ~description:"Number of events to skip"
      Parameter.Codec.(refine Pagination.Offset.of_int32 int32)
  in
  Pagination.make
    ~limit:(Option.value limit ~default:Pagination.Limit.default)
    ~offset:(Option.value offset ~default:Pagination.Offset.zero)

let starred_by_of params actor =
  match params.starred with
  | Some value when String.equal (String.lowercase_ascii (String.trim value)) "true" ->
      Some actor
  | _ -> None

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
  let required = auth.required in
  let actor context = user_id (Handler_context.auth context) in
  let legacy_group =
    Endpoint.group ~prefix:[ "api"; "registry" ] ~tags:[ "Registry" ] ()
  in
  let project_group =
    Endpoint.group ~prefix:[ "api"; "projects" ] ~tags:[ "Registry" ] ()
  in
  (* Deprecated alias: resolve the caller's default project first. *)
  let legacy_project context = service.default_project ~actor:(actor context) in
  let list context =
    let params = Handler_context.params context in
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.list ~actor:(actor context)
      (filter_of ~starred_by:(starred_by_of params (actor context)) project_id params)
  in
  let create context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.create ~actor:(actor context) ~project_id (Handler_context.body context)
  in
  let get id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.get ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
  in
  let update id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.update_metadata ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
      (Handler_context.body context)
  in
  let delete id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.delete ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
  in
  let list_versions id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.list_versions ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
  in
  let get_version id number context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.get_version ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
      (Int32.to_int number)
  in
  let save id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.save ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
      (Handler_context.body context)
  in
  let resolve id context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.resolve ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
      (Handler_context.params context)
  in
  let assign id tag context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    let* () =
      service.assign ~actor:(actor context) ~project_id (Entry_id.of_int64 id) tag
        (Handler_context.body context)
    in
    service.get ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
  in
  let unassign id tag context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    let* () =
      service.unassign ~actor:(actor context) ~project_id (Entry_id.of_int64 id) tag
    in
    service.get ~actor:(actor context) ~project_id (Entry_id.of_int64 id)
  in
  let list_tags context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.list_tags ~actor:(actor context) project_id
  in
  let delete_tag tag context =
    let open App_effect.Syntax in
    let* project_id = legacy_project context in
    service.delete_tag ~actor:(actor context) project_id tag
  in
  (* Canonical project-scoped handlers: the project is the route parameter. *)
  let project_of value = Project_id.of_int64 value in
  let p_list project context =
    let params = Handler_context.params context in
    service.list ~actor:(actor context)
      (filter_of
         ~starred_by:(starred_by_of params (actor context))
         (project_of project) params)
  in
  let p_create project context =
    service.create ~actor:(actor context) ~project_id:(project_of project)
      (Handler_context.body context)
  in
  let p_get project id context =
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_update project id context =
    service.update_metadata ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
      (Handler_context.body context)
  in
  let p_delete project id context =
    service.delete ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_list_versions project id context =
    service.list_versions ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_get_version project id number context =
    service.get_version ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id) (Int32.to_int number)
  in
  let p_save project id context =
    service.save ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
      (Handler_context.body context)
  in
  let p_resolve project id context =
    service.resolve ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
      (Handler_context.params context)
  in
  let p_assign project id tag context =
    let open App_effect.Syntax in
    let* () =
      service.assign ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id) tag
        (Handler_context.body context)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_unassign project id tag context =
    let open App_effect.Syntax in
    let* () =
      service.unassign ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id) tag
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_list_activity project context =
    service.list_activity ~actor:(actor context) ~project_id:(project_of project) None
      (Handler_context.params context)
  in
  let p_entry_activity project id context =
    service.list_activity ~actor:(actor context) ~project_id:(project_of project)
      (Some (Entry_id.of_int64 id))
      (Handler_context.params context)
  in
  let p_list_comments project id context =
    service.list_comments ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_create_comment project id context =
    let (request : Registry_dto.create_comment_input) = Handler_context.body context in
    service.create_comment ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id) ~body:request.body ~version_number:request.version_number
      ~parent_id:request.parent_id
  in
  let p_update_comment project comment context =
    let (request : Registry_dto.update_comment_input) = Handler_context.body context in
    service.update_comment ~actor:(actor context) ~project_id:(project_of project)
      ~comment_id:comment ~body:request.body
  in
  let p_delete_comment project comment context =
    service.delete_comment ~actor:(actor context) ~project_id:(project_of project)
      ~comment_id:comment
  in
  let p_resolve_comment project comment context =
    service.set_comment_resolved ~actor:(actor context) ~project_id:(project_of project)
      ~comment_id:comment ~resolved:true
  in
  let p_unresolve_comment project comment context =
    service.set_comment_resolved ~actor:(actor context) ~project_id:(project_of project)
      ~comment_id:comment ~resolved:false
  in
  let p_add_owner project id user context =
    let open App_effect.Syntax in
    let* () =
      service.add_owner ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id) (User_id.of_int64 user)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_remove_owner project id user context =
    let open App_effect.Syntax in
    let* () =
      service.remove_owner ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id) (User_id.of_int64 user)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_watch project id context =
    let open App_effect.Syntax in
    let* () =
      service.watch ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_unwatch project id context =
    let open App_effect.Syntax in
    let* () =
      service.unwatch ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_star project id context =
    let open App_effect.Syntax in
    let* () =
      service.star ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let p_unstar project id context =
    let open App_effect.Syntax in
    let* () =
      service.unstar ~actor:(actor context) ~project_id:(project_of project)
        (Entry_id.of_int64 id)
    in
    service.get ~actor:(actor context) ~project_id:(project_of project)
      (Entry_id.of_int64 id)
  in
  let entry_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_codec
  in
  let entry_detail_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_detail_codec
  in
  let tags_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "tags")
      handler ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Tags in use" Registry_dto.tags_codec)
      ~summary ~operation_id ~group
  in
  let delete_tag_endpoint ~group handler ~summary ~operation_id =
    Endpoint.No_content.delete
      Route.(root / "tags" /: tag_name)
      handler ~auth:required ~request:Endpoint.no_request ~summary ~operation_id ~group
  in
  let list_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "entries")
      handler ~auth:required ~request:list_request
      ~response:
        (Endpoint.json_response ~description:"Registry entries"
           Registry_dto.entry_list_codec)
      ~summary ~operation_id ~group
  in
  let create_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.post
      Route.(root / "entries")
      handler ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.create_body
      ~response:(entry_detail_response ~status:`Created "Created entry")
      ~summary ~operation_id ~group
  in
  let get_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id)
      handler ~auth:required ~request:Endpoint.no_request
      ~response:(entry_detail_response "Entry")
      ~summary ~operation_id ~group
  in
  let update_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.patch
      Route.(root / "entries" /: entry_id)
      handler ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.update_body
      ~response:(entry_response "Updated entry")
      ~summary ~operation_id ~group
  in
  let delete_endpoint ~group handler ~summary ~operation_id =
    Endpoint.No_content.delete
      Route.(root / "entries" /: entry_id)
      handler ~auth:required ~request:Endpoint.no_request ~summary ~operation_id ~group
  in
  let list_versions_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "versions")
      handler ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Versions" Registry_dto.version_list_codec)
      ~summary ~operation_id ~group
  in
  let save_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.post
      Route.(root / "entries" /: entry_id / "versions")
      handler ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.save_body
      ~response:
        (Endpoint.json_response ~description:"Saved version"
           Registry_dto.save_response_codec)
      ~summary ~operation_id ~group
  in
  let get_version_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "versions" /: version_number)
      handler ~auth:required ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Version" Registry_dto.version_codec)
      ~summary ~operation_id ~group
  in
  let resolve_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.get
      Route.(root / "entries" /: entry_id / "resolve")
      handler ~auth:required ~request:resolve_request
      ~response:
        (Endpoint.json_response ~description:"Resolved version"
           Registry_dto.version_codec)
      ~summary ~operation_id ~group
  in
  let assign_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.put
      Route.(root / "entries" /: entry_id / "tags" /: tag_name)
      handler ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.assign_body
      ~response:(entry_detail_response "Assigned tag")
      ~summary ~operation_id ~group
  in
  let unassign_endpoint ~group handler ~summary ~operation_id =
    Endpoint.Json.delete
      Route.(root / "entries" /: entry_id / "tags" /: tag_name)
      handler ~auth:required ~request:Endpoint.no_request
      ~response:(entry_detail_response "Unassigned tag")
      ~summary ~operation_id ~group
  in
  let legacy =
    [
      tags_endpoint ~group:legacy_group list_tags ~summary:"List tags"
        ~operation_id:"listRegistryTags";
      delete_tag_endpoint ~group:legacy_group delete_tag ~summary:"Delete a tag"
        ~operation_id:"deleteRegistryTag";
      list_endpoint ~group:legacy_group list ~summary:"List entries"
        ~operation_id:"listRegistryEntries";
      create_endpoint ~group:legacy_group create ~summary:"Create an entry"
        ~operation_id:"createRegistryEntry";
      get_endpoint ~group:legacy_group get ~summary:"Get an entry"
        ~operation_id:"getRegistryEntry";
      update_endpoint ~group:legacy_group update ~summary:"Update an entry"
        ~operation_id:"updateRegistryEntry";
      delete_endpoint ~group:legacy_group delete ~summary:"Delete an entry"
        ~operation_id:"deleteRegistryEntry";
      list_versions_endpoint ~group:legacy_group list_versions ~summary:"List versions"
        ~operation_id:"listRegistryVersions";
      save_endpoint ~group:legacy_group save ~summary:"Save a version"
        ~operation_id:"saveRegistryVersion";
      get_version_endpoint ~group:legacy_group get_version ~summary:"Get a version"
        ~operation_id:"getRegistryVersion";
      resolve_endpoint ~group:legacy_group resolve ~summary:"Resolve an entry"
        ~operation_id:"resolveRegistryEntry";
      assign_endpoint ~group:legacy_group assign ~summary:"Assign a tag"
        ~operation_id:"assignRegistryTag";
      unassign_endpoint ~group:legacy_group unassign ~summary:"Unassign a tag"
        ~operation_id:"unassignRegistryTag";
    ]
  in
  let scoped =
    [
      Endpoint.Json.get
        Route.(root /: project_id / "entries")
        p_list ~auth:required ~request:list_request
        ~response:
          (Endpoint.json_response ~description:"Registry entries"
             Registry_dto.entry_list_codec)
        ~summary:"List entries" ~operation_id:"listProjectRegistryEntries"
        ~group:project_group;
      Endpoint.Json.post
        Route.(root /: project_id / "entries")
        p_create ~auth:required ~request:Endpoint.no_request
        ~body:Registry_dto.create_body
        ~response:(entry_detail_response ~status:`Created "Created entry")
        ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry"
        ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "entries" /: entry_id)
        p_get ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Entry")
        ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
        ~group:project_group;
      Endpoint.Json.patch
        Route.(root /: project_id / "entries" /: entry_id)
        p_update ~auth:required ~request:Endpoint.no_request
        ~body:Registry_dto.update_body
        ~response:(entry_response "Updated entry")
        ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry"
        ~group:project_group;
      Endpoint.No_content.delete
        Route.(root /: project_id / "entries" /: entry_id)
        p_delete ~auth:required ~request:Endpoint.no_request ~summary:"Delete an entry"
        ~operation_id:"deleteProjectRegistryEntry" ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "entries" /: entry_id / "versions")
        p_list_versions ~auth:required ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Versions"
             Registry_dto.version_list_codec)
        ~summary:"List versions" ~operation_id:"listProjectRegistryVersions"
        ~group:project_group;
      Endpoint.Json.post
        Route.(root /: project_id / "entries" /: entry_id / "versions")
        p_save ~auth:required ~request:Endpoint.no_request ~body:Registry_dto.save_body
        ~response:
          (Endpoint.json_response ~description:"Saved version"
             Registry_dto.save_response_codec)
        ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion"
        ~group:project_group;
      Endpoint.Json.get
        Route.(
          root /: project_id / "entries" /: entry_id / "versions" /: version_number)
        p_get_version ~auth:required ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Version" Registry_dto.version_codec)
        ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion"
        ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "entries" /: entry_id / "resolve")
        p_resolve ~auth:required ~request:resolve_request
        ~response:
          (Endpoint.json_response ~description:"Resolved version"
             Registry_dto.version_codec)
        ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry"
        ~group:project_group;
      Endpoint.Json.put
        Route.(root /: project_id / "entries" /: entry_id / "tags" /: tag_name)
        p_assign ~auth:required ~request:Endpoint.no_request
        ~body:Registry_dto.assign_body
        ~response:(entry_detail_response "Assigned tag")
        ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag"
        ~group:project_group;
      Endpoint.Json.delete
        Route.(root /: project_id / "entries" /: entry_id / "tags" /: tag_name)
        p_unassign ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Unassigned tag")
        ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag"
        ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "activity")
        p_list_activity ~auth:required ~request:activity_request
        ~response:
          (Endpoint.json_response ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Project activity" ~operation_id:"listProjectActivity"
        ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "entries" /: entry_id / "activity")
        p_entry_activity ~auth:required ~request:activity_request
        ~response:
          (Endpoint.json_response ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Entry activity" ~operation_id:"listEntryActivity" ~group:project_group;
      Endpoint.Json.get
        Route.(root /: project_id / "entries" /: entry_id / "comments")
        p_list_comments ~auth:required ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Comments"
             Registry_dto.comment_list_codec)
        ~summary:"List comments" ~operation_id:"listEntryComments" ~group:project_group;
      Endpoint.Json.post
        Route.(root /: project_id / "entries" /: entry_id / "comments")
        p_create_comment ~auth:required ~request:Endpoint.no_request
        ~body:Registry_dto.create_comment_body
        ~response:
          (Endpoint.json_response ~status:`Created ~description:"Created comment"
             Registry_dto.comment_codec)
        ~summary:"Create a comment" ~operation_id:"createEntryComment"
        ~group:project_group;
      Endpoint.Json.patch
        Route.(root /: project_id / "comments" /: comment_id)
        p_update_comment ~auth:required ~request:Endpoint.no_request
        ~body:Registry_dto.update_comment_body
        ~response:
          (Endpoint.json_response ~description:"Updated comment"
             Registry_dto.comment_codec)
        ~summary:"Update a comment" ~operation_id:"updateEntryComment"
        ~group:project_group;
      Endpoint.No_content.delete
        Route.(root /: project_id / "comments" /: comment_id)
        p_delete_comment ~auth:required ~request:Endpoint.no_request
        ~summary:"Delete a comment" ~operation_id:"deleteEntryComment"
        ~group:project_group;
      Endpoint.Json.post_result
        Route.(root /: project_id / "comments" /: comment_id / "resolve")
        p_resolve_comment ~auth:required ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Resolved comment"
             Registry_dto.comment_codec)
        ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment"
        ~group:project_group;
      Endpoint.Json.post_result
        Route.(root /: project_id / "comments" /: comment_id / "unresolve")
        p_unresolve_comment ~auth:required ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Unresolved comment"
             Registry_dto.comment_codec)
        ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment"
        ~group:project_group;
      Endpoint.Json.post_result
        Route.(root /: project_id / "entries" /: entry_id / "owners" /: owner_id)
        p_add_owner ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Added owner")
        ~summary:"Add an owner" ~operation_id:"addEntryOwner" ~group:project_group;
      Endpoint.Json.delete
        Route.(root /: project_id / "entries" /: entry_id / "owners" /: owner_id)
        p_remove_owner ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Removed owner")
        ~summary:"Remove an owner" ~operation_id:"removeEntryOwner" ~group:project_group;
      Endpoint.Json.post_result
        Route.(root /: project_id / "entries" /: entry_id / "watch")
        p_watch ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Watching")
        ~summary:"Watch an entry" ~operation_id:"watchEntry" ~group:project_group;
      Endpoint.Json.delete
        Route.(root /: project_id / "entries" /: entry_id / "watch")
        p_unwatch ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Not watching")
        ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry" ~group:project_group;
      Endpoint.Json.post_result
        Route.(root /: project_id / "entries" /: entry_id / "star")
        p_star ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Starred")
        ~summary:"Star an entry" ~operation_id:"starEntry" ~group:project_group;
      Endpoint.Json.delete
        Route.(root /: project_id / "entries" /: entry_id / "star")
        p_unstar ~auth:required ~request:Endpoint.no_request
        ~response:(entry_detail_response "Unstarred")
        ~summary:"Unstar an entry" ~operation_id:"unstarEntry" ~group:project_group;
    ]
  in
  legacy @ scoped

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes
