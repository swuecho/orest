(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Every route is project-scoped:
   /api/projects/:project/entries… *)

type authentication = Account.t Authentication.scheme

let user_id (authenticated : Account.t Authentication.authenticated) =
  (Authentication.principal authenticated : Account.t).id

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier"
    Request_decoder.Codec.(map Entry_id.of_int64 (brand ~component:"EntryId" id))

let project_id =
  Route.param ~name:"project" ~description:"Project identifier"
    Request_decoder.Codec.(map Project_id.of_int64 (brand ~component:"ProjectId" id))

let version_number =
  Route.param ~name:"number" ~description:"Version number"
    Request_decoder.Codec.(map Int32.to_int int32)

let tag_name =
  Route.param ~name:"tag" ~description:"Tag name"
    Request_decoder.Codec.(refine Tag_name.parse string)

let comment_id =
  Route.param ~name:"comment" ~description:"Comment identifier"
    Request_decoder.Codec.(brand ~component:"CommentId" id)

let owner_id =
  Route.param ~name:"user" ~description:"User identifier"
    Request_decoder.Codec.(map User_id.of_int64 (brand ~component:"UserId" id))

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

(* Every registry route is project-scoped. Naming the prefix once keeps the
   [/api/projects/:project] segment out of every endpoint and turns its parameter into
   each handler's leading argument. A prefix is a function, not a value; {!Route.scope}
   documents why. *)
let project route = Route.scope Route.(root /: project_id) route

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
  let required = Authentication.map user_id auth.required in
    let project_group =
    Group.make ~prefix:[ "api"; "projects" ] ~tags:[ "Registry" ] ()
  in
  let module Api = Endpoint.Controller.Make (struct
    type context = User_id.t

    let auth = required
    let group = Some project_group
  end) in
  let p_list project actor params =
    let params = Lazy.force params in
    service.list ~actor
      (filter_of ~starred_by:(starred_by_of params actor) project params)
  in
  let p_create project actor body _ =
    service.create ~actor ~project_id:project body
  in
  let p_get project id actor _ = service.get ~actor ~project_id:project id in
  let p_update project id actor body _ =
    service.update_metadata ~actor ~project_id:project id body
  in
  let p_delete project id actor _ = service.delete ~actor ~project_id:project id in
  let p_list_versions project id actor _ =
    service.list_versions ~actor ~project_id:project id
  in
  let p_get_version project id number actor _ =
    service.get_version ~actor ~project_id:project id number
  in
  let p_save project id actor body _ =
    service.save ~actor ~project_id:project id body
  in
  let p_resolve project id actor params =
    service.resolve ~actor ~project_id:project id (Lazy.force params)
  in
  (* A membership change answers with the entry it changed, so the client needs no
     second request. *)
  let and_get project id actor change =
    let open App_effect.Syntax in
    let* () = change in
    service.get ~actor ~project_id:project id
  in
  let p_assign project id tag actor body _ =
    and_get project id actor (service.assign ~actor ~project_id:project id tag body)
  in
  let p_unassign project id tag actor _ =
    and_get project id actor (service.unassign ~actor ~project_id:project id tag)
  in
  let p_list_activity project actor params =
    service.list_activity ~actor ~project_id:project None (Lazy.force params)
  in
  let p_entry_activity project id actor params =
    service.list_activity ~actor ~project_id:project (Some id) (Lazy.force params)
  in
  let p_list_comments project id actor _ =
    service.list_comments ~actor ~project_id:project id
  in
  let p_create_comment project id actor (body : Registry_dto.create_comment_input) _ =
    service.create_comment ~actor ~project_id:project id ~body:body.body
      ~version_number:body.version_number ~parent_id:body.parent_id
  in
  let p_update_comment project comment actor
      (body : Registry_dto.update_comment_input) _ =
    service.update_comment ~actor ~project_id:project ~comment_id:comment
      ~body:body.body
  in
  let p_delete_comment project comment actor _ =
    service.delete_comment ~actor ~project_id:project ~comment_id:comment
  in
  let set_comment_resolved resolved project comment actor () _ =
    service.set_comment_resolved ~actor ~project_id:project ~comment_id:comment
      ~resolved
  in
  let p_resolve_comment = set_comment_resolved true in
  let p_unresolve_comment = set_comment_resolved false in
  let p_add_owner project id user actor () _ =
    and_get project id actor (service.add_owner ~actor ~project_id:project id user)
  in
  let p_remove_owner project id user actor _ =
    and_get project id actor (service.remove_owner ~actor ~project_id:project id user)
  in
  let p_watch project id actor () _ =
    and_get project id actor (service.watch ~actor ~project_id:project id)
  in
  let p_unwatch project id actor _ =
    and_get project id actor (service.unwatch ~actor ~project_id:project id)
  in
  let p_star project id actor () _ =
    and_get project id actor (service.star ~actor ~project_id:project id)
  in
  let p_unstar project id actor _ =
    and_get project id actor (service.unstar ~actor ~project_id:project id)
  in
  let entry_response ?status description =
    Response.json ?status ~description Registry_dto.entry_codec
  in
  let entry_detail_response ?status description =
    Response.json ?status ~description Registry_dto.entry_detail_codec
  in
  let scoped =
    [
      Api.get
        (project Route.(root / "entries"))
        p_list ~request:list_request
        ~response:
          (Response.json ~description:"Registry entries"
             Registry_dto.entry_list_codec)
        ~summary:"List entries" ~operation_id:"listProjectRegistryEntries";
      Api.post
        (project Route.(root / "entries"))
        p_create ~body:Registry_dto.create_body
        ~response:(entry_detail_response ~status:`Created "Created entry")
        ~summary:"Create an entry" ~operation_id:"createProjectRegistryEntry";
      Api.get
        (project Route.(root / "entries" /: entry_id))
        p_get
        ~response:(entry_detail_response "Entry")
        ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry";
      Api.patch
        (project Route.(root / "entries" /: entry_id))
        p_update ~body:Registry_dto.update_body
        ~response:(entry_response "Updated entry")
        ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry";
      Api.delete
        (project Route.(root / "entries" /: entry_id))
        p_delete ~response:(Response.no_content ())
        ~summary:"Delete an entry" ~operation_id:"deleteProjectRegistryEntry";
      Api.get
        (project Route.(root / "entries" /: entry_id / "versions"))
        p_list_versions
        ~response:
          (Response.json ~description:"Versions"
             Registry_dto.version_list_codec)
        ~summary:"List versions" ~operation_id:"listProjectRegistryVersions";
      Api.post
        (project Route.(root / "entries" /: entry_id / "versions"))
        p_save ~body:Registry_dto.save_body
        ~response:
          (Response.json ~description:"Saved version"
             Registry_dto.save_response_codec)
        ~summary:"Save a version" ~operation_id:"saveProjectRegistryVersion";
      Api.get
        (project Route.(root / "entries" /: entry_id / "versions" /: version_number))
        p_get_version
        ~response:
          (Response.json ~description:"Version" Registry_dto.version_codec)
        ~summary:"Get a version" ~operation_id:"getProjectRegistryVersion";
      Api.get
        (project Route.(root / "entries" /: entry_id / "resolve"))
        p_resolve ~request:resolve_request
        ~response:
          (Response.json ~description:"Resolved version"
             Registry_dto.version_codec)
        ~summary:"Resolve an entry" ~operation_id:"resolveProjectRegistryEntry";
      Api.put
        (project Route.(root / "entries" /: entry_id / "tags" /: tag_name))
        p_assign ~body:Registry_dto.assign_body
        ~response:(entry_detail_response "Assigned tag")
        ~summary:"Assign a tag" ~operation_id:"assignProjectRegistryTag";
      Api.delete
        (project Route.(root / "entries" /: entry_id / "tags" /: tag_name))
        p_unassign
        ~response:(entry_detail_response "Unassigned tag")
        ~summary:"Unassign a tag" ~operation_id:"unassignProjectRegistryTag";
      Api.get
        (project Route.(root / "activity"))
        p_list_activity ~request:activity_request
        ~response:
          (Response.json ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Project activity" ~operation_id:"listProjectActivity";
      Api.get
        (project Route.(root / "entries" /: entry_id / "activity"))
        p_entry_activity ~request:activity_request
        ~response:
          (Response.json ~description:"Activity"
             Registry_dto.activity_list_codec)
        ~summary:"Entry activity" ~operation_id:"listEntryActivity";
      Api.get
        (project Route.(root / "entries" /: entry_id / "comments"))
        p_list_comments
        ~response:
          (Response.json ~description:"Comments"
             Registry_dto.comment_list_codec)
        ~summary:"List comments" ~operation_id:"listEntryComments";
      Api.post
        (project Route.(root / "entries" /: entry_id / "comments"))
        p_create_comment ~body:Registry_dto.create_comment_body
        ~response:
          (Response.json ~status:`Created ~description:"Created comment"
             Registry_dto.comment_codec)
        ~summary:"Create a comment" ~operation_id:"createEntryComment";
      Api.patch
        (project Route.(root / "comments" /: comment_id))
        p_update_comment ~body:Registry_dto.update_comment_body
        ~response:
          (Response.json ~description:"Updated comment"
             Registry_dto.comment_codec)
        ~summary:"Update a comment" ~operation_id:"updateEntryComment";
      Api.delete
        (project Route.(root / "comments" /: comment_id))
        p_delete_comment ~response:(Response.no_content ())
        ~summary:"Delete a comment" ~operation_id:"deleteEntryComment";
      Api.post
        (project Route.(root / "comments" /: comment_id / "resolve"))
        p_resolve_comment ~body:Api_codec.Request.no_body
        ~response:
          (Response.json ~description:"Resolved comment"
             Registry_dto.comment_codec)
        ~summary:"Resolve a comment" ~operation_id:"resolveEntryComment";
      Api.post
        (project Route.(root / "comments" /: comment_id / "unresolve"))
        p_unresolve_comment ~body:Api_codec.Request.no_body
        ~response:
          (Response.json ~description:"Unresolved comment"
             Registry_dto.comment_codec)
        ~summary:"Unresolve a comment" ~operation_id:"unresolveEntryComment";
      Api.post
        (project Route.(root / "entries" /: entry_id / "owners" /: owner_id))
        p_add_owner ~body:Api_codec.Request.no_body
        ~response:(entry_detail_response "Added owner")
        ~summary:"Add an owner" ~operation_id:"addEntryOwner";
      Api.delete
        (project Route.(root / "entries" /: entry_id / "owners" /: owner_id))
        p_remove_owner
        ~response:(entry_detail_response "Removed owner")
        ~summary:"Remove an owner" ~operation_id:"removeEntryOwner";
      Api.post
        (project Route.(root / "entries" /: entry_id / "watch"))
        p_watch ~body:Api_codec.Request.no_body
        ~response:(entry_detail_response "Watching")
        ~summary:"Watch an entry" ~operation_id:"watchEntry";
      Api.delete
        (project Route.(root / "entries" /: entry_id / "watch"))
        p_unwatch
        ~response:(entry_detail_response "Not watching")
        ~summary:"Unwatch an entry" ~operation_id:"unwatchEntry";
      Api.post
        (project Route.(root / "entries" /: entry_id / "star"))
        p_star ~body:Api_codec.Request.no_body
        ~response:(entry_detail_response "Starred")
        ~summary:"Star an entry" ~operation_id:"starEntry";
      Api.delete
        (project Route.(root / "entries" /: entry_id / "star"))
        p_unstar
        ~response:(entry_detail_response "Unstarred")
        ~summary:"Unstar an entry" ~operation_id:"unstarEntry";
    ]
  in
  scoped

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes
