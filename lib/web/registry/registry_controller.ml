(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Every route is project-scoped:
   /api/projects/:project/entries… *)

type authentication = Account.t Authentication.scheme

let user_id (authenticated : Account.t Authentication.authenticated) =
  (Authentication.principal authenticated : Account.t).id

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier"
    Request_decoder.Codec.(map Entry_id.of_int64 id)

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Request_decoder.Codec.(map Project_id.of_int64 id)

let version_number =
  Route.param ~name:"number" ~description:"Version number"
    Request_decoder.Codec.(map Int32.to_int int32)

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Request_decoder.Codec.(refine Tag_name.parse string)

let comment_id =
  Route.param ~name:"comment" ~description:"Comment identifier" Request_decoder.Codec.id

let owner_id =
  Route.param ~name:"user" ~description:"User identifier"
    Request_decoder.Codec.(map User_id.of_int64 id)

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
      Request_decoder.Codec.(refine Entry_kind.of_string string)
  and+ tag =
    Request_decoder.optional_query ~name:"tag" ~description:"Filter by tag"
      Request_decoder.Codec.(refine Tag_name.parse string)
  and+ status =
    Request_decoder.optional_query ~name:"status" ~description:"Filter by status"
      Request_decoder.Codec.(refine Entry_status.of_string string)
  and+ starred =
    Request_decoder.optional_query ~name:"starred"
      ~description:"Only entries the caller has starred (true)"
      Request_decoder.Codec.bool
  and+ query =
    Request_decoder.optional_query ~name:"q" ~description:"Filter by name"
      Request_decoder.Codec.string
  and+ limit =
    Request_decoder.default Pagination.Limit.default
      (Request_decoder.optional_query ~name:"limit"
         ~description:"Maximum number of entries (1-100)"
         Request_decoder.Codec.(refine Pagination.Limit.of_int32 int32))
  and+ offset =
    Request_decoder.default Pagination.Offset.zero
      (Request_decoder.optional_query ~name:"offset"
         ~description:"Number of entries to skip"
         Request_decoder.Codec.(refine Pagination.Offset.of_int32 int32))
  in
  ({ kind; tag; status; starred; query; pagination = Pagination.make ~limit ~offset }
    : list_params)

let resolve_request =
  Request_decoder.optional_query ~name:"tag" ~description:"Tag to resolve"
    Request_decoder.Codec.(refine Tag_name.parse string)

let activity_request =
  let open Request_decoder.Syntax in
  let+ limit =
    Request_decoder.default Pagination.Limit.default
      (Request_decoder.optional_query ~name:"limit"
         ~description:"Maximum number of events (1-100)"
         Request_decoder.Codec.(refine Pagination.Limit.of_int32 int32))
  and+ offset =
    Request_decoder.default Pagination.Offset.zero
      (Request_decoder.optional_query ~name:"offset"
         ~description:"Number of events to skip"
         Request_decoder.Codec.(refine Pagination.Offset.of_int32 int32))
  in
  Pagination.make ~limit ~offset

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
  let required = auth.required in
  let actor context = user_id (Handler_context.auth context) in
  let project_group =
    Endpoint.group ~prefix:[ "api"; "projects" ] ~tags:[ "Registry" ] ()
  in
  let module Api = Endpoint.Controller.Make (struct
    type context = Account.t Authentication.authenticated

    let auth = required
    let group = Some project_group
  end) in
  let p_list project context =
    let params = Handler_context.params context in
    service.list ~actor:(actor context)
      (filter_of ~starred_by:(starred_by_of params (actor context)) project params)
  in
  let p_create project context =
    service.create ~actor:(actor context) ~project_id:project
      (Handler_context.body context)
  in
  let p_get project id context =
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_update project id context =
    service.update_metadata ~actor:(actor context) ~project_id:project id
      (Handler_context.body context)
  in
  let p_delete project id context =
    service.delete ~actor:(actor context) ~project_id:project id
  in
  let p_list_versions project id context =
    service.list_versions ~actor:(actor context) ~project_id:project id
  in
  let p_get_version project id number context =
    service.get_version ~actor:(actor context) ~project_id:project id number
  in
  let p_save project id context =
    service.save ~actor:(actor context) ~project_id:project id
      (Handler_context.body context)
  in
  let p_resolve project id context =
    service.resolve ~actor:(actor context) ~project_id:project id
      (Handler_context.params context)
  in
  let p_assign project id tag context =
    let open App_effect.Syntax in
    let* () =
      service.assign ~actor:(actor context) ~project_id:project id tag
        (Handler_context.body context)
    in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_unassign project id tag context =
    let open App_effect.Syntax in
    let* () = service.unassign ~actor:(actor context) ~project_id:project id tag in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_list_activity project context =
    service.list_activity ~actor:(actor context) ~project_id:project None
      (Handler_context.params context)
  in
  let p_entry_activity project id context =
    service.list_activity ~actor:(actor context) ~project_id:project (Some id)
      (Handler_context.params context)
  in
  let p_list_comments project id context =
    service.list_comments ~actor:(actor context) ~project_id:project id
  in
  let p_create_comment project id context =
    let (request : Registry_dto.create_comment_input) = Handler_context.body context in
    service.create_comment ~actor:(actor context) ~project_id:project id
      ~body:request.body ~version_number:request.version_number
      ~parent_id:request.parent_id
  in
  let p_update_comment project comment context =
    let (request : Registry_dto.update_comment_input) = Handler_context.body context in
    service.update_comment ~actor:(actor context) ~project_id:project
      ~comment_id:comment ~body:request.body
  in
  let p_delete_comment project comment context =
    service.delete_comment ~actor:(actor context) ~project_id:project
      ~comment_id:comment
  in
  let p_resolve_comment project comment context =
    service.set_comment_resolved ~actor:(actor context) ~project_id:project
      ~comment_id:comment ~resolved:true
  in
  let p_unresolve_comment project comment context =
    service.set_comment_resolved ~actor:(actor context) ~project_id:project
      ~comment_id:comment ~resolved:false
  in
  let p_add_owner project id user context =
    let open App_effect.Syntax in
    let* () = service.add_owner ~actor:(actor context) ~project_id:project id user in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_remove_owner project id user context =
    let open App_effect.Syntax in
    let* () = service.remove_owner ~actor:(actor context) ~project_id:project id user in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_watch project id context =
    let open App_effect.Syntax in
    let* () = service.watch ~actor:(actor context) ~project_id:project id in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_unwatch project id context =
    let open App_effect.Syntax in
    let* () = service.unwatch ~actor:(actor context) ~project_id:project id in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_star project id context =
    let open App_effect.Syntax in
    let* () = service.star ~actor:(actor context) ~project_id:project id in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let p_unstar project id context =
    let open App_effect.Syntax in
    let* () = service.unstar ~actor:(actor context) ~project_id:project id in
    service.get ~actor:(actor context) ~project_id:project id
  in
  let entry_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_codec
  in
  let entry_detail_response ?status description =
    Endpoint.json_response ?status ~description Registry_dto.entry_detail_codec
  in
  let scoped =
    [
      Api.get
        Route.(root /: project_id / "entries")
        p_list ~request:list_request
        ~response:
          (Endpoint.json_response ~description:"Registry entries"
             Registry_dto.entry_list_codec)
        ~summary:"List entries" ~operation_id:"listProjectRegistryEntries";
      Api.post
        Route.(root /: project_id / "entries")
        p_create ~request:Endpoint.no_request ~body:Registry_dto.create_body
        ~response:(entry_detail_response ~status:`Created "Created entry")
        ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry";
      Api.get
        Route.(root /: project_id / "entries" /: entry_id)
        p_get ~request:Endpoint.no_request
        ~response:(entry_detail_response "Entry")
        ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry";
      Api.patch
        Route.(root /: project_id / "entries" /: entry_id)
        p_update ~request:Endpoint.no_request ~body:Registry_dto.update_body
        ~response:(entry_response "Updated entry")
        ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry";
      Api.delete_no_content
        Route.(root /: project_id / "entries" /: entry_id)
        p_delete ~request:Endpoint.no_request ~summary:"Delete an entry"
        ~operation_id:"deleteProjectRegistryEntry";
      Api.get
        Route.(root /: project_id / "entries" /: entry_id / "versions")
        p_list_versions ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Versions"
             Registry_dto.version_list_codec)
        ~summary:"List versions" ~operation_id:"listProjectRegistryVersions";
      Api.post
        Route.(root /: project_id / "entries" /: entry_id / "versions")
        p_save ~request:Endpoint.no_request ~body:Registry_dto.save_body
        ~response:
          (Endpoint.json_response ~description:"Saved version"
             Registry_dto.save_response_codec)
        ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion";
      Api.get
        Route.(
          root /: project_id / "entries" /: entry_id / "versions" /: version_number)
        p_get_version ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Version" Registry_dto.version_codec)
        ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion";
      Api.get
        Route.(root /: project_id / "entries" /: entry_id / "resolve")
        p_resolve ~request:resolve_request
        ~response:
          (Endpoint.json_response ~description:"Resolved version"
             Registry_dto.version_codec)
        ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry";
      Api.put
        Route.(root /: project_id / "entries" /: entry_id / "tags" /: tag_name)
        p_assign ~request:Endpoint.no_request ~body:Registry_dto.assign_body
        ~response:(entry_detail_response "Assigned tag")
        ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag";
      Api.delete
        Route.(root /: project_id / "entries" /: entry_id / "tags" /: tag_name)
        p_unassign ~request:Endpoint.no_request
        ~response:(entry_detail_response "Unassigned tag")
        ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag";
      Api.get
        Route.(root /: project_id / "activity")
        p_list_activity ~request:activity_request
        ~response:
          (Endpoint.json_response ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Project activity" ~operation_id:"listProjectActivity";
      Api.get
        Route.(root /: project_id / "entries" /: entry_id / "activity")
        p_entry_activity ~request:activity_request
        ~response:
          (Endpoint.json_response ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Entry activity" ~operation_id:"listEntryActivity";
      Api.get
        Route.(root /: project_id / "entries" /: entry_id / "comments")
        p_list_comments ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Comments"
             Registry_dto.comment_list_codec)
        ~summary:"List comments" ~operation_id:"listEntryComments";
      Api.post
        Route.(root /: project_id / "entries" /: entry_id / "comments")
        p_create_comment ~request:Endpoint.no_request
        ~body:Registry_dto.create_comment_body
        ~response:
          (Endpoint.json_response ~status:`Created ~description:"Created comment"
             Registry_dto.comment_codec)
        ~summary:"Create a comment" ~operation_id:"createEntryComment";
      Api.patch
        Route.(root /: project_id / "comments" /: comment_id)
        p_update_comment ~request:Endpoint.no_request
        ~body:Registry_dto.update_comment_body
        ~response:
          (Endpoint.json_response ~description:"Updated comment"
             Registry_dto.comment_codec)
        ~summary:"Update a comment" ~operation_id:"updateEntryComment";
      Api.delete_no_content
        Route.(root /: project_id / "comments" /: comment_id)
        p_delete_comment ~request:Endpoint.no_request ~summary:"Delete a comment"
        ~operation_id:"deleteEntryComment";
      Api.post_result
        Route.(root /: project_id / "comments" /: comment_id / "resolve")
        p_resolve_comment ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Resolved comment"
             Registry_dto.comment_codec)
        ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment";
      Api.post_result
        Route.(root /: project_id / "comments" /: comment_id / "unresolve")
        p_unresolve_comment ~request:Endpoint.no_request
        ~response:
          (Endpoint.json_response ~description:"Unresolved comment"
             Registry_dto.comment_codec)
        ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment";
      Api.post_result
        Route.(root /: project_id / "entries" /: entry_id / "owners" /: owner_id)
        p_add_owner ~request:Endpoint.no_request
        ~response:(entry_detail_response "Added owner")
        ~summary:"Add an owner" ~operation_id:"addEntryOwner";
      Api.delete
        Route.(root /: project_id / "entries" /: entry_id / "owners" /: owner_id)
        p_remove_owner ~request:Endpoint.no_request
        ~response:(entry_detail_response "Removed owner")
        ~summary:"Remove an owner" ~operation_id:"removeEntryOwner";
      Api.post_result
        Route.(root /: project_id / "entries" /: entry_id / "watch")
        p_watch ~request:Endpoint.no_request
        ~response:(entry_detail_response "Watching")
        ~summary:"Watch an entry" ~operation_id:"watchEntry";
      Api.delete
        Route.(root /: project_id / "entries" /: entry_id / "watch")
        p_unwatch ~request:Endpoint.no_request
        ~response:(entry_detail_response "Not watching")
        ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry";
      Api.post_result
        Route.(root /: project_id / "entries" /: entry_id / "star")
        p_star ~request:Endpoint.no_request
        ~response:(entry_detail_response "Starred")
        ~summary:"Star an entry" ~operation_id:"starEntry";
      Api.delete
        Route.(root /: project_id / "entries" /: entry_id / "star")
        p_unstar ~request:Endpoint.no_request
        ~response:(entry_detail_response "Unstarred")
        ~summary:"Unstar an entry" ~operation_id:"unstarEntry";
    ]
  in
  scoped

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes
