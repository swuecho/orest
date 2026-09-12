open App_effect.Syntax

type create_input = {
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
}

type save_input = {
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  base_version : int option;
}

type metadata_input = {
  description : string option;
  visibility : Entry_visibility.t option;
  status : Entry_status.t option;
}

type view = {
  entry : Entry.t;
  latest : Entry_version.t option;
  tags : Tag_assignment.t list;
  owners : User_id.t list;
  watchers : User_id.t list;
  starred : bool;
  comment_count : int;
}

type save_result = { version : Entry_version.t; created : bool }

type t = {
  create :
    actor:User_id.t -> project_id:Project_id.t -> create_input -> view App_effect.t;
  default_project : actor:User_id.t -> Project_id.t App_effect.t;
  get : actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> view App_effect.t;
  list : actor:User_id.t -> Entry_filter.t -> Entry.t list App_effect.t;
  update_metadata :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    metadata_input ->
    Entry.t App_effect.t;
  delete :
    actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t;
  list_versions :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Entry_version.t list App_effect.t;
  get_version :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    int ->
    Entry_version.t App_effect.t;
  save :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    save_input ->
    save_result App_effect.t;
  resolve :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Tag_name.t option ->
    Entry_version.t App_effect.t;
  list_assignments :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Tag_assignment.t list App_effect.t;
  assign :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Tag_name.t ->
    int ->
    unit App_effect.t;
  unassign :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Tag_name.t ->
    unit App_effect.t;
  list_tags : actor:User_id.t -> Project_id.t -> Tag_name.t list App_effect.t;
  delete_tag : actor:User_id.t -> Project_id.t -> Tag_name.t -> unit App_effect.t;
  list_activity :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t option ->
    Pagination.t ->
    Activity.t list App_effect.t;
  list_comments :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    Entry_comment.t list App_effect.t;
  create_comment :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    body:string ->
    version_number:int option ->
    parent_id:int64 option ->
    Entry_comment.t App_effect.t;
  update_comment :
    actor:User_id.t ->
    project_id:Project_id.t ->
    comment_id:int64 ->
    body:string ->
    Entry_comment.t App_effect.t;
  delete_comment :
    actor:User_id.t -> project_id:Project_id.t -> comment_id:int64 -> unit App_effect.t;
  set_comment_resolved :
    actor:User_id.t ->
    project_id:Project_id.t ->
    comment_id:int64 ->
    resolved:bool ->
    Entry_comment.t App_effect.t;
  add_owner :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    User_id.t ->
    unit App_effect.t;
  remove_owner :
    actor:User_id.t ->
    project_id:Project_id.t ->
    Entry_id.t ->
    User_id.t ->
    unit App_effect.t;
  watch : actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t;
  unwatch :
    actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t;
  star : actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t;
  unstar : actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t;
}

let newest = function [] -> None | version :: _ -> Some version
let forbidden capability = App_error.Forbidden (Capability.to_string capability)

let can_view role ~actor (entry : Entry.t) =
  match entry.visibility with
  | Entry_visibility.Project -> true
  | Entry_visibility.Private ->
      Team_role.rank role >= Team_role.rank Team_role.Admin
      || User_id.equal actor entry.created_by

let create ~(workspace : Workspace_port.t) (repository : Entry_port.t) =
  let authorize ~actor ~project capability =
    let* role = workspace.project_role actor project in
    match role with
    | None -> App_effect.fail (App_error.Not_found "project")
    | Some role when Access.allows role capability -> App_effect.return role
    | Some _ -> App_effect.fail (forbidden capability)
  in
  let move_capability ~project tag =
    let+ protected = workspace.project_tag_protected project tag in
    if protected then Capability.Move_protected_tag else Capability.Move_tag
  in
  let with_entry ~actor ~project_id ~entry_id capability =
    let* entry =
      Application_result.required ~resource:"entry" (repository.find entry_id)
    in
    if not (Project_id.equal entry.project_id project_id) then
      App_effect.fail (App_error.Not_found "entry")
    else
      let* role = authorize ~actor ~project:entry.project_id capability in
      App_effect.return (entry, role)
  in
  let view ~actor (entry : Entry.t) =
    let* versions = repository.list_versions entry.id in
    let* tags = repository.list_assignments entry.id in
    let* owners = repository.list_owners entry.id in
    let* watchers = repository.list_watchers entry.id in
    let* starred = repository.is_starred entry.id actor in
    let+ comment_count = repository.count_comments entry.id in
    { entry; latest = newest versions; tags; owners; watchers; starred; comment_count }
  in
  let create ~actor ~project_id (input : create_input) =
    let* _ = authorize ~actor ~project:project_id Capability.Create_entry in
    let request : Entry_port.new_entry =
      {
        project_id;
        kind = input.kind;
        name = input.name;
        description = input.description;
        content = input.content;
        format = input.format;
        message = input.message;
        author_id = actor;
      }
    in
    let* entry, _version = repository.create request in
    view ~actor entry
  in
  let get ~actor ~project_id entry_id =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then view ~actor entry
    else App_effect.fail (App_error.Not_found "entry")
  in
  let list ~actor (filter : Entry_filter.t) =
    let* role = authorize ~actor ~project:filter.project_id Capability.View in
    let+ entries = repository.list filter in
    List.filter (can_view role ~actor) entries
  in
  let update_metadata ~actor ~project_id entry_id (input : metadata_input) =
    let* entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Edit_entry in
    let update : Entry_port.metadata_update =
      {
        description = input.description;
        visibility = Option.value input.visibility ~default:entry.visibility;
        status = Option.value input.status ~default:entry.status;
      }
    in
    Application_result.required ~resource:"entry"
      (repository.update_metadata entry_id actor update)
  in
  let delete ~actor ~project_id entry_id =
    let* _entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Delete_entry in
    repository.delete entry_id
  in
  let list_versions ~actor ~project_id entry_id =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then repository.list_versions entry_id
    else App_effect.fail (App_error.Not_found "entry")
  in
  let get_version ~actor ~project_id entry_id number =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then
      Application_result.required ~resource:"version"
        (repository.find_version entry_id number)
    else App_effect.fail (App_error.Not_found "entry")
  in
  let save ~actor ~project_id entry_id (input : save_input) =
    let* entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Edit_entry in
    match entry.status with
    | Entry_status.Archived -> App_effect.fail (App_error.Conflict "entry is archived")
    | Entry_status.Active -> (
        let request : Entry_port.save =
          {
            entry_id;
            content = input.content;
            format = input.format;
            message = input.message;
            author_id = actor;
            base_version = input.base_version;
          }
        in
        let* outcome = repository.save request in
        match outcome with
        | Entry_port.Saved { version; created } ->
            App_effect.return { version; created }
        | Entry_port.Stale _ -> App_effect.fail (App_error.Conflict "version")
        | Entry_port.Entry_missing -> App_effect.fail (App_error.Not_found "entry"))
  in
  let resolve ~actor ~project_id entry_id tag =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then
      Application_result.required ~resource:"entry" (repository.resolve entry_id tag)
    else App_effect.fail (App_error.Not_found "entry")
  in
  let list_assignments ~actor ~project_id entry_id =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then repository.list_assignments entry_id
    else App_effect.fail (App_error.Not_found "entry")
  in
  let assign ~actor ~project_id entry_id tag version_number =
    let* entry, _ = with_entry ~actor ~project_id ~entry_id Capability.View in
    let* capability = move_capability ~project:entry.project_id tag in
    let* _ = authorize ~actor ~project:entry.project_id capability in
    let* version =
      Application_result.required ~resource:"version"
        (repository.find_version entry_id version_number)
    in
    repository.assign entry_id tag version.Entry_version.id actor
  in
  let unassign ~actor ~project_id entry_id tag =
    let* entry, _ = with_entry ~actor ~project_id ~entry_id Capability.View in
    let* capability = move_capability ~project:entry.project_id tag in
    let* _ = authorize ~actor ~project:entry.project_id capability in
    repository.unassign entry_id tag actor
  in
  let list_tags ~actor project_id =
    let* _ = authorize ~actor ~project:project_id Capability.View in
    repository.list_tags project_id
  in
  let delete_tag ~actor project_id tag =
    let* _ = authorize ~actor ~project:project_id Capability.Manage_tags in
    repository.delete_tag project_id tag
  in
  let list_activity ~actor ~project_id entry_id pagination =
    let* _ = authorize ~actor ~project:project_id Capability.View in
    match entry_id with
    | None -> repository.list_activity project_id None pagination
    | Some entry_id ->
        let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
        if can_view role ~actor entry then
          repository.list_activity project_id (Some entry_id) pagination
        else App_effect.fail (App_error.Not_found "entry")
  in
  let comment_context ~actor ~project_id comment_id =
    let* comment =
      Application_result.required ~resource:"comment"
        (repository.find_comment comment_id)
    in
    let* entry =
      Application_result.required ~resource:"entry"
        (repository.find comment.Entry_comment.entry_id)
    in
    if not (Project_id.equal entry.project_id project_id) then
      App_effect.fail (App_error.Not_found "comment")
    else
      let* role = authorize ~actor ~project:project_id Capability.View in
      App_effect.return (comment, role)
  in
  let list_comments ~actor ~project_id entry_id =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then repository.list_comments entry_id
    else App_effect.fail (App_error.Not_found "entry")
  in
  let create_comment ~actor ~project_id entry_id ~body ~version_number ~parent_id =
    let* _entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Edit_entry in
    let request : Entry_port.new_comment =
      { project_id; entry_id; version_number; parent_id; author_id = actor; body }
    in
    repository.create_comment request
  in
  let update_comment ~actor ~project_id ~comment_id ~body =
    let* comment, role = comment_context ~actor ~project_id comment_id in
    if not (Access.allows role Capability.Edit_entry) then
      App_effect.fail (forbidden Capability.Edit_entry)
    else if not (User_id.equal comment.author_id actor) then
      App_effect.fail (App_error.Forbidden "comment")
    else
      Application_result.required ~resource:"comment"
        (repository.update_comment comment.entry_id comment_id body)
  in
  let delete_comment ~actor ~project_id ~comment_id =
    let* comment, role = comment_context ~actor ~project_id comment_id in
    if
      User_id.equal comment.author_id actor
      || Team_role.rank role >= Team_role.rank Team_role.Admin
    then repository.delete_comment comment.entry_id comment_id
    else App_effect.fail (App_error.Forbidden "comment")
  in
  let with_viewable_entry ~actor ~project_id ~entry_id f =
    let* entry, role = with_entry ~actor ~project_id ~entry_id Capability.View in
    if can_view role ~actor entry then f ()
    else App_effect.fail (App_error.Not_found "entry")
  in
  let add_owner ~actor ~project_id entry_id user =
    let* _entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Edit_entry in
    repository.add_owner entry_id user actor
  in
  let remove_owner ~actor ~project_id entry_id user =
    let* _entry, _ = with_entry ~actor ~project_id ~entry_id Capability.Edit_entry in
    repository.remove_owner entry_id user actor
  in
  let watch ~actor ~project_id entry_id =
    with_viewable_entry ~actor ~project_id ~entry_id (fun () ->
        repository.watch entry_id actor)
  in
  let unwatch ~actor ~project_id entry_id =
    with_viewable_entry ~actor ~project_id ~entry_id (fun () ->
        repository.unwatch entry_id actor)
  in
  let star ~actor ~project_id entry_id =
    with_viewable_entry ~actor ~project_id ~entry_id (fun () ->
        repository.star entry_id actor)
  in
  let unstar ~actor ~project_id entry_id =
    with_viewable_entry ~actor ~project_id ~entry_id (fun () ->
        repository.unstar entry_id actor)
  in
  let set_comment_resolved ~actor ~project_id ~comment_id ~resolved =
    let* comment, role = comment_context ~actor ~project_id comment_id in
    if
      User_id.equal comment.author_id actor
      || Team_role.rank role >= Team_role.rank Team_role.Admin
    then
      Application_result.required ~resource:"comment"
        (if resolved then repository.resolve_comment comment.entry_id comment_id actor
         else repository.unresolve_comment comment.entry_id comment_id)
    else App_effect.fail (App_error.Forbidden "comment")
  in
  {
    create;
    default_project = (fun ~actor -> workspace.ensure_default_project actor);
    get;
    list;
    update_metadata;
    delete;
    list_versions;
    get_version;
    save;
    resolve;
    list_assignments;
    assign;
    unassign;
    list_tags;
    delete_tag;
    list_activity;
    list_comments;
    create_comment;
    update_comment;
    delete_comment;
    set_comment_resolved;
    add_owner;
    remove_owner;
    watch;
    unwatch;
    star;
    unstar;
  }
