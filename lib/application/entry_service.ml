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

type view = {
  entry : Entry.t;
  latest : Entry_version.t option;
  tags : Tag_assignment.t list;
}

type save_result = { version : Entry_version.t; created : bool }

type t = {
  create : author_id:User_id.t -> create_input -> view App_effect.t;
  get : Entry_id.t -> view App_effect.t;
  list : Entry_filter.t -> Entry.t list App_effect.t;
  update_description : Entry_id.t -> string option -> Entry.t App_effect.t;
  delete : Entry_id.t -> unit App_effect.t;
  list_versions : Entry_id.t -> Entry_version.t list App_effect.t;
  get_version : Entry_id.t -> int -> Entry_version.t App_effect.t;
  save : user_id:User_id.t -> Entry_id.t -> save_input -> save_result App_effect.t;
  resolve : Entry_id.t -> Tag_name.t option -> Entry_version.t App_effect.t;
  list_assignments : Entry_id.t -> Tag_assignment.t list App_effect.t;
  assign : user_id:User_id.t -> Entry_id.t -> Tag_name.t -> int -> unit App_effect.t;
  unassign : Entry_id.t -> Tag_name.t -> unit App_effect.t;
  list_tags : unit -> Tag_name.t list App_effect.t;
  delete_tag : Tag_name.t -> unit App_effect.t;
}

let newest = function [] -> None | version :: _ -> Some version

let create (repository : Entry_port.t) =
  let view (entry : Entry.t) =
    let* versions = repository.list_versions entry.id in
    let+ tags = repository.list_assignments entry.id in
    { entry; latest = newest versions; tags }
  in
  let create ~author_id (input : create_input) =
    let request : Entry_port.new_entry =
      {
        kind = input.kind;
        name = input.name;
        description = input.description;
        content = input.content;
        format = input.format;
        message = input.message;
        author_id;
      }
    in
    let+ entry, version = repository.create request in
    { entry; latest = Some version; tags = [] }
  in
  let get entry_id =
    let* entry =
      Application_result.required ~resource:"entry" (repository.find entry_id)
    in
    view entry
  in
  let update_description entry_id description =
    let* entry =
      Application_result.required ~resource:"entry"
        (repository.update_description entry_id description)
    in
    App_effect.return entry
  in
  let get_version entry_id number =
    Application_result.required ~resource:"version"
      (repository.find_version entry_id number)
  in
  let save ~user_id entry_id (input : save_input) =
    let request : Entry_port.save =
      {
        entry_id;
        content = input.content;
        format = input.format;
        message = input.message;
        author_id = user_id;
        base_version = input.base_version;
      }
    in
    let* outcome = repository.save request in
    match outcome with
    | Entry_port.Saved { version; created } -> App_effect.return { version; created }
    | Entry_port.Stale _ -> App_effect.fail (App_error.Conflict "version")
    | Entry_port.Entry_missing -> App_effect.fail (App_error.Not_found "entry")
  in
  let resolve entry_id tag =
    Application_result.required ~resource:"entry" (repository.resolve entry_id tag)
  in
  let assign ~user_id entry_id tag version_number =
    let* _entry =
      Application_result.required ~resource:"entry" (repository.find entry_id)
    in
    let* version =
      Application_result.required ~resource:"version"
        (repository.find_version entry_id version_number)
    in
    repository.assign entry_id tag version.Entry_version.id user_id
  in
  {
    create;
    get;
    list = repository.list;
    update_description;
    delete = repository.delete;
    list_versions = repository.list_versions;
    get_version;
    save;
    resolve;
    list_assignments = repository.list_assignments;
    assign;
    unassign = repository.unassign;
    list_tags = repository.list_tags;
    delete_tag = repository.delete_tag;
  }
