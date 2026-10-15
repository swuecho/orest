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
type t = { workspace : Workspace_port.t; repository : Entry_port.t }

let newest = function [] -> None | version :: _ -> Some version
let forbidden capability = App_error.Forbidden (Capability.to_string capability)

let can_view role ~actor (entry : Entry.t) =
  match entry.visibility with
  | Entry_visibility.Project -> true
  | Entry_visibility.Private ->
      Team_role.rank role >= Team_role.rank Team_role.Admin
      || User_id.equal actor entry.created_by

let authorize { workspace; _ } ~actor ~project capability =
  let* role = workspace.project_role actor project in
  match role with
  | None -> App_effect.fail (App_error.Not_found "project")
  | Some role when Access.allows role capability -> App_effect.return role
  | Some _ -> App_effect.fail (forbidden capability)

let move_capability { workspace; _ } ~project tag =
  let+ protected = workspace.project_tag_protected project tag in
  if protected then Capability.Move_protected_tag else Capability.Move_tag

let with_entry ({ repository; _ } as service) ~actor ~project_id ~entry_id capability =
  let* entry =
    Application_result.required ~resource:"entry" (repository.find entry_id)
  in
  if not (Project_id.equal entry.project_id project_id) then
    App_effect.fail (App_error.Not_found "entry")
  else
    let* role = authorize service ~actor ~project:entry.project_id capability in
    App_effect.return (entry, role)

let view { repository; _ } ~actor (entry : Entry.t) =
  let* versions = repository.list_versions entry.id in
  let* tags = repository.list_assignments entry.id in
  let* owners = repository.list_owners entry.id in
  let* watchers = repository.list_watchers entry.id in
  let* starred = repository.is_starred entry.id actor in
  let+ comment_count = repository.count_comments entry.id in
  { entry; latest = newest versions; tags; owners; watchers; starred; comment_count }

let create ({ repository; _ } as service) ~actor ~project_id (input : create_input) =
  let* _ = authorize service ~actor ~project:project_id Capability.Create_entry in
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
  view service ~actor entry

let get service ~actor ~project_id entry_id =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then view service ~actor entry
  else App_effect.fail (App_error.Not_found "entry")

let list ({ repository; _ } as service) ~actor (filter : Entry_filter.t) =
  let* role = authorize service ~actor ~project:filter.project_id Capability.View in
  let+ entries = repository.list filter in
  List.filter (can_view role ~actor) entries

let update_metadata ({ repository; _ } as service) ~actor ~project_id entry_id
    (input : metadata_input) =
  let* entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Edit_entry
  in
  let update : Entry_port.metadata_update =
    {
      description = input.description;
      visibility = Option.value input.visibility ~default:entry.visibility;
      status = Option.value input.status ~default:entry.status;
    }
  in
  Application_result.required ~resource:"entry"
    (repository.update_metadata entry_id actor update)

let delete ({ repository; _ } as service) ~actor ~project_id entry_id =
  let* _entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Delete_entry
  in
  repository.delete entry_id

let list_versions ({ repository; _ } as service) ~actor ~project_id entry_id =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then repository.list_versions entry_id
  else App_effect.fail (App_error.Not_found "entry")

let get_version ({ repository; _ } as service) ~actor ~project_id entry_id number =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then
    Application_result.required ~resource:"version"
      (repository.find_version entry_id number)
  else App_effect.fail (App_error.Not_found "entry")

let save ({ repository; _ } as service) ~actor ~project_id entry_id (input : save_input)
    =
  let* entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Edit_entry
  in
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
      | Entry_port.Saved { version; created } -> App_effect.return { version; created }
      | Entry_port.Stale _ -> App_effect.fail (App_error.Conflict "version")
      | Entry_port.Entry_missing -> App_effect.fail (App_error.Not_found "entry"))

let resolve ({ repository; _ } as service) ~actor ~project_id entry_id tag =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then
    Application_result.required ~resource:"entry" (repository.resolve entry_id tag)
  else App_effect.fail (App_error.Not_found "entry")

let list_assignments ({ repository; _ } as service) ~actor ~project_id entry_id =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then repository.list_assignments entry_id
  else App_effect.fail (App_error.Not_found "entry")

let assign ({ repository; _ } as service) ~actor ~project_id entry_id tag version_number
    =
  let* entry, _ = with_entry service ~actor ~project_id ~entry_id Capability.View in
  let* capability = move_capability service ~project:entry.project_id tag in
  let* _ = authorize service ~actor ~project:entry.project_id capability in
  let* version =
    Application_result.required ~resource:"version"
      (repository.find_version entry_id version_number)
  in
  repository.assign entry_id tag version actor

let unassign ({ repository; _ } as service) ~actor ~project_id entry_id tag =
  let* entry, _ = with_entry service ~actor ~project_id ~entry_id Capability.View in
  let* capability = move_capability service ~project:entry.project_id tag in
  let* _ = authorize service ~actor ~project:entry.project_id capability in
  repository.unassign entry_id tag actor

let list_activity ({ repository; _ } as service) ~actor ~project_id entry_id pagination
    =
  let* _ = authorize service ~actor ~project:project_id Capability.View in
  match entry_id with
  | None -> repository.list_activity project_id None pagination
  | Some entry_id ->
      let* entry, role =
        with_entry service ~actor ~project_id ~entry_id Capability.View
      in
      if can_view role ~actor entry then
        repository.list_activity project_id (Some entry_id) pagination
      else App_effect.fail (App_error.Not_found "entry")

let comment_context ({ repository; _ } as service) ~actor ~project_id comment_id =
  let* comment =
    Application_result.required ~resource:"comment" (repository.find_comment comment_id)
  in
  let* entry =
    Application_result.required ~resource:"entry"
      (repository.find comment.Entry_comment.entry_id)
  in
  if not (Project_id.equal entry.project_id project_id) then
    App_effect.fail (App_error.Not_found "comment")
  else
    let* role = authorize service ~actor ~project:project_id Capability.View in
    App_effect.return (comment, role)

let list_comments ({ repository; _ } as service) ~actor ~project_id entry_id =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then repository.list_comments entry_id
  else App_effect.fail (App_error.Not_found "entry")

let create_comment ({ repository; _ } as service) ~actor ~project_id entry_id ~body
    ~version_number ~parent_id =
  let* _entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Edit_entry
  in
  let request : Entry_port.new_comment =
    { project_id; entry_id; version_number; parent_id; author_id = actor; body }
  in
  repository.create_comment request

let update_comment ({ repository; _ } as service) ~actor ~project_id ~comment_id ~body =
  let* comment, role = comment_context service ~actor ~project_id comment_id in
  if not (Access.allows role Capability.Edit_entry) then
    App_effect.fail (forbidden Capability.Edit_entry)
  else if not (User_id.equal comment.author_id actor) then
    App_effect.fail (App_error.Forbidden "comment")
  else
    Application_result.required ~resource:"comment"
      (repository.update_comment comment.entry_id comment_id body)

let delete_comment ({ repository; _ } as service) ~actor ~project_id ~comment_id =
  let* comment, role = comment_context service ~actor ~project_id comment_id in
  if
    User_id.equal comment.author_id actor
    || Team_role.rank role >= Team_role.rank Team_role.Admin
  then repository.delete_comment comment.entry_id comment_id
  else App_effect.fail (App_error.Forbidden "comment")

let with_viewable_entry service ~actor ~project_id ~entry_id f =
  let* entry, role = with_entry service ~actor ~project_id ~entry_id Capability.View in
  if can_view role ~actor entry then f ()
  else App_effect.fail (App_error.Not_found "entry")

let add_owner ({ repository; _ } as service) ~actor ~project_id entry_id user =
  let* _entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Edit_entry
  in
  repository.add_owner entry_id user actor

let remove_owner ({ repository; _ } as service) ~actor ~project_id entry_id user =
  let* _entry, _ =
    with_entry service ~actor ~project_id ~entry_id Capability.Edit_entry
  in
  repository.remove_owner entry_id user actor

let watch ({ repository; _ } as service) ~actor ~project_id entry_id =
  with_viewable_entry service ~actor ~project_id ~entry_id (fun () ->
      repository.watch entry_id actor)

let unwatch ({ repository; _ } as service) ~actor ~project_id entry_id =
  with_viewable_entry service ~actor ~project_id ~entry_id (fun () ->
      repository.unwatch entry_id actor)

let star ({ repository; _ } as service) ~actor ~project_id entry_id =
  with_viewable_entry service ~actor ~project_id ~entry_id (fun () ->
      repository.star entry_id actor)

let unstar ({ repository; _ } as service) ~actor ~project_id entry_id =
  with_viewable_entry service ~actor ~project_id ~entry_id (fun () ->
      repository.unstar entry_id actor)

let set_comment_resolved ({ repository; _ } as service) ~actor ~project_id ~comment_id
    ~resolved =
  let* comment, role = comment_context service ~actor ~project_id comment_id in
  if
    User_id.equal comment.author_id actor
    || Team_role.rank role >= Team_role.rank Team_role.Admin
  then
    Application_result.required ~resource:"comment"
      (if resolved then repository.resolve_comment comment.entry_id comment_id actor
       else repository.unresolve_comment comment.entry_id comment_id)
  else App_effect.fail (App_error.Forbidden "comment")
