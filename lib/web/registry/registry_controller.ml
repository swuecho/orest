(* HTTP delivery for the registry feature. Controllers parse inputs, resolve the acting
   user's project, and invoke the entry service; they contain no persistence,
   authorization, or versioning rules. Every route is project-scoped:
   /api/projects/:project/entries… *)

type authentication = User_id.t Authentication.policy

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

let endpoints ~(auth : authentication) (service : Entry_service.t) =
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
  let scoped =
    [
      Endpoint.implement ~auth (Registry_api.list_project_registry_entries ()) p_list;
      Endpoint.implement ~auth (Registry_api.create_project_registry_entry ()) p_create;
      Endpoint.implement ~auth (Registry_api.get_project_registry_entry ()) p_get;
      Endpoint.implement ~auth (Registry_api.update_project_registry_entry ()) p_update;
      Endpoint.implement ~auth (Registry_api.delete_project_registry_entry ()) p_delete;
      Endpoint.implement ~auth
        (Registry_api.list_project_registry_versions ())
        p_list_versions;
      Endpoint.implement ~auth (Registry_api.save_project_registry_version ()) p_save;
      Endpoint.implement ~auth
        (Registry_api.get_project_registry_version ())
        p_get_version;
      Endpoint.implement ~auth
        (Registry_api.resolve_project_registry_entry ())
        p_resolve;
      Endpoint.implement ~auth (Registry_api.assign_project_registry_tag ()) p_assign;
      Endpoint.implement ~auth
        (Registry_api.unassign_project_registry_tag ())
        p_unassign;
      Endpoint.implement ~auth (Registry_api.list_project_activity ()) p_list_activity;
      Endpoint.implement ~auth (Registry_api.list_entry_activity ()) p_entry_activity;
      Endpoint.implement ~auth (Registry_api.list_entry_comments ()) p_list_comments;
      Endpoint.implement ~auth (Registry_api.create_entry_comment ()) p_create_comment;
      Endpoint.implement ~auth (Registry_api.update_entry_comment ()) p_update_comment;
      Endpoint.implement ~auth (Registry_api.delete_entry_comment ()) p_delete_comment;
      Endpoint.implement ~auth (Registry_api.resolve_entry_comment ()) p_resolve_comment;
      Endpoint.implement ~auth
        (Registry_api.unresolve_entry_comment ())
        p_unresolve_comment;
      Endpoint.implement ~auth (Registry_api.add_entry_owner ()) p_add_owner;
      Endpoint.implement ~auth (Registry_api.remove_entry_owner ()) p_remove_owner;
      Endpoint.implement ~auth (Registry_api.watch_entry ()) p_watch;
      Endpoint.implement ~auth (Registry_api.unwatch_entry ()) p_unwatch;
      Endpoint.implement ~auth (Registry_api.star_entry ()) p_star;
      Endpoint.implement ~auth (Registry_api.unstar_entry ()) p_unstar;
    ]
  in
  scoped
