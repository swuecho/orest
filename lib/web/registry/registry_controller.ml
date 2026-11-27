(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Every route is project-scoped:
   /api/projects/:project/entries… *)

type authentication = User_id.t Authentication.policy

let validate_create (request : Registry_dto.create_request) =
  let open Validation.Syntax in
  let+ kind = Validation.parsed ~field:"kind" Entry_kind.of_string request.kind
  and+ name = Validation.parsed ~field:"name" Entry_name.parse request.name
  and+ content = Validation.parsed ~field:"content" Entry_content.parse request.content
  and+ format = Validation.parsed ~field:"format" Entry_format.of_string request.format
  and+ description =
    Registry_dto.validate_optional_text "description" request.description
  and+ message = Registry_dto.validate_optional_text "message" request.message in
  ({ kind; name; content; format; message; description } : Entry_service.create_input)

let validate_save (request : Registry_dto.save_request) =
  let open Validation.Syntax in
  let+ content = Validation.parsed ~field:"content" Entry_content.parse request.content
  and+ format = Validation.parsed ~field:"format" Entry_format.of_string request.format
  and+ message = Registry_dto.validate_optional_text "message" request.message in
  ({ content; format; message; base_version = request.base_version }
    : Entry_service.save_input)

let validate_update (request : Registry_dto.update_request) =
  let open Validation.Syntax in
  let+ description =
    Registry_dto.validate_optional_text "description" request.description
  and+ visibility =
    Validation.optional_parsed ~field:"visibility" Entry_visibility.of_string
      request.visibility
  and+ status =
    Validation.optional_parsed ~field:"status" Entry_status.of_string request.status
  in
  ({ description; visibility; status } : Entry_service.metadata_input)

let entry_detail_of (view : Entry_service.view) : Registry_dto.entry_detail =
  {
    entry = view.entry;
    latest = Option.map Registry_dto.version_summary_of view.latest;
    tags = List.map Registry_dto.tag_assignment_of view.tags;
    owners = List.map User_id.to_int64 view.owners;
    watchers = List.map User_id.to_int64 view.watchers;
    starred = view.starred;
    comment_count = view.comment_count;
  }

let save_response_of (result : Entry_service.save_result) : Registry_dto.save_response =
  {
    entry_id = Entry_id.to_int64 result.version.entry_id;
    version = result.version.number;
    created = result.created;
    content_hash = Entry_content.hash result.version.content;
    created_at = result.version.created_at;
  }

let starred_by_of (params : Registry_api.list_params) actor =
  match params.starred with Some true -> Some actor | Some false | None -> None

let filter_of ~starred_by project_id (params : Registry_api.list_params) :
    Entry_filter.t =
  {
    Entry_filter.project_id;
    kind = params.kind;
    tag = params.tag;
    status = params.status;
    starred_by;
    query = params.query;
    pagination = params.pagination;
  }

let endpoints () : (authentication, Entry_service.t) Endpoint.deferred list =
  let p_list service project params actor () =
    Entry_service.list service ~actor
      (filter_of ~starred_by:(starred_by_of params actor) project params)
  in
  let p_create service project actor body =
    Entry_service.create service ~actor ~project_id:project body
  in
  let p_get service project id actor () =
    Entry_service.get service ~actor ~project_id:project id
  in
  let p_update service project id actor body =
    Entry_service.update_metadata service ~actor ~project_id:project id body
  in
  let p_delete service project id actor () =
    Entry_service.delete service ~actor ~project_id:project id
  in
  let p_list_versions service project id actor () =
    Entry_service.list_versions service ~actor ~project_id:project id
  in
  let p_get_version service project id number actor () =
    Entry_service.get_version service ~actor ~project_id:project id number
  in
  let p_save service project id actor body =
    Entry_service.save service ~actor ~project_id:project id body
  in
  let p_resolve service project id tag actor () =
    Entry_service.resolve service ~actor ~project_id:project id tag
  in
  (* A membership change answers with the entry it changed, so the client needs no
     second request. *)
  let and_get service project id actor change =
    let open App_effect.Syntax in
    let* () = change in
    Entry_service.get service ~actor ~project_id:project id
  in
  let p_assign service project id tag actor body =
    and_get service project id actor
      (Entry_service.assign service ~actor ~project_id:project id tag body)
  in
  let p_unassign service project id tag actor () =
    and_get service project id actor
      (Entry_service.unassign service ~actor ~project_id:project id tag)
  in
  let p_list_activity service project page actor () =
    Entry_service.list_activity service ~actor ~project_id:project None page
  in
  let p_entry_activity service project id page actor () =
    Entry_service.list_activity service ~actor ~project_id:project (Some id) page
  in
  let p_list_comments service project id actor () =
    Entry_service.list_comments service ~actor ~project_id:project id
  in
  let p_create_comment service project id actor
      (body : Registry_dto.create_comment_input) =
    Entry_service.create_comment service ~actor ~project_id:project id ~body:body.body
      ~version_number:body.version_number ~parent_id:body.parent_id
  in
  let p_update_comment service project comment actor
      (body : Registry_dto.update_comment_input) =
    Entry_service.update_comment service ~actor ~project_id:project ~comment_id:comment
      ~body:body.body
  in
  let p_delete_comment service project comment actor () =
    Entry_service.delete_comment service ~actor ~project_id:project ~comment_id:comment
  in
  let set_comment_resolved resolved service project comment actor () =
    Entry_service.set_comment_resolved service ~actor ~project_id:project
      ~comment_id:comment ~resolved
  in
  let p_resolve_comment = set_comment_resolved true in
  let p_unresolve_comment = set_comment_resolved false in
  let p_add_owner service project id user actor () =
    and_get service project id actor
      (Entry_service.add_owner service ~actor ~project_id:project id user)
  in
  let p_remove_owner service project id user actor () =
    and_get service project id actor
      (Entry_service.remove_owner service ~actor ~project_id:project id user)
  in
  let p_watch service project id actor () =
    and_get service project id actor
      (Entry_service.watch service ~actor ~project_id:project id)
  in
  let p_unwatch service project id actor () =
    and_get service project id actor
      (Entry_service.unwatch service ~actor ~project_id:project id)
  in
  let p_star service project id actor () =
    and_get service project id actor
      (Entry_service.star service ~actor ~project_id:project id)
  in
  let p_unstar service project id actor () =
    and_get service project id actor
      (Entry_service.unstar service ~actor ~project_id:project id)
  in
  let scoped =
    [
      Endpoint.defer ~auth:Fun.id (Registry_api.list_project_registry_entries ()) p_list;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.create_project_registry_entry ()
        |> Spec.validate_body validate_create
        |> Spec.contramap_response entry_detail_of)
        p_create;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.get_project_registry_entry ()
        |> Spec.contramap_response entry_detail_of)
        p_get;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.update_project_registry_entry ()
        |> Spec.validate_body validate_update)
        p_update;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.delete_project_registry_entry ())
        p_delete;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.list_project_registry_versions ())
        p_list_versions;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.save_project_registry_version ()
        |> Spec.validate_body validate_save
        |> Spec.contramap_response save_response_of)
        p_save;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.get_project_registry_version ())
        p_get_version;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.resolve_project_registry_entry ())
        p_resolve;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.assign_project_registry_tag ()
        |> Spec.contramap_response entry_detail_of)
        p_assign;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.unassign_project_registry_tag ()
        |> Spec.contramap_response entry_detail_of)
        p_unassign;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.list_project_activity ())
        p_list_activity;
      Endpoint.defer ~auth:Fun.id (Registry_api.list_entry_activity ()) p_entry_activity;
      Endpoint.defer ~auth:Fun.id (Registry_api.list_entry_comments ()) p_list_comments;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.create_entry_comment ())
        p_create_comment;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.update_entry_comment ())
        p_update_comment;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.delete_entry_comment ())
        p_delete_comment;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.resolve_entry_comment ())
        p_resolve_comment;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.unresolve_entry_comment ())
        p_unresolve_comment;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.add_entry_owner () |> Spec.contramap_response entry_detail_of)
        p_add_owner;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.remove_entry_owner () |> Spec.contramap_response entry_detail_of)
        p_remove_owner;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.watch_entry () |> Spec.contramap_response entry_detail_of)
        p_watch;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.unwatch_entry () |> Spec.contramap_response entry_detail_of)
        p_unwatch;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.star_entry () |> Spec.contramap_response entry_detail_of)
        p_star;
      Endpoint.defer ~auth:Fun.id
        (Registry_api.unstar_entry () |> Spec.contramap_response entry_detail_of)
        p_unstar;
    ]
  in
  scoped
