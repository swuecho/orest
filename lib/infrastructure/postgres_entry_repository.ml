(* PostgreSQL implementation of the registry port. The append-only save rule lives
   here: the entry row is locked, the newest version is compared by content hash, and
   a new version is inserted only when the content differs. *)

open App_effect.Syntax

type raw_save =
  | Raw_saved of Queries.registry_entry_version_row * bool
  | Raw_stale of int
  | Raw_missing

let decode_entry ~operation (row : Queries.registry_entry_row) :
    (Entry.t, App_error.t) result =
  let open Result.Syntax in
  let+ kind = Stored_value.parse ~operation ~field:"kind" Entry_kind.of_string row.kind
  and+ name = Stored_value.parse ~operation ~field:"name" Entry_name.parse row.name in
  ({
     id = Entry_id.of_int64 row.id;
     kind;
     name;
     description = row.description;
     created_by = User_id.of_int64 row.created_by;
     created_at = row.created_at;
     updated_at = row.updated_at;
   }
    : Entry.t)

let decode_version ~operation (row : Queries.registry_entry_version_row) :
    (Entry_version.t, App_error.t) result =
  let open Result.Syntax in
  let+ format =
    Stored_value.parse ~operation ~field:"format" Entry_format.of_string row.format
  in
  ({
     id = row.id;
     entry_id = Entry_id.of_int64 row.entry_id;
     number = Int32.to_int row.version_number;
     content = Entry_content.of_string row.content;
     format;
     message = row.message;
     author_id = User_id.of_int64 row.author_id;
     created_at = row.created_at;
   }
    : Entry_version.t)

let decode_assignment ~operation (row : Queries.ListRegistryEntryTags.row) :
    (Tag_assignment.t, App_error.t) result =
  let open Result.Syntax in
  let+ tag = Stored_value.parse ~operation ~field:"tag" Tag_name.parse row.tag in
  ({
     tag;
     version_id = row.version_id;
     version_number = Int32.to_int row.version_number;
     assigned_by = User_id.of_int64 row.assigned_by;
     assigned_at = row.assigned_at;
   }
    : Tag_assignment.t)

let create (database : Database.t) : Entry_port.t =
  let entry_conflict =
    Postgres_error.known_conflict
      ~constraints:[ ("registry_entries_kind_name_key", "entry") ]
  in
  let create (request : Entry_port.new_entry) =
    let operation = Queries.CreateRegistryEntry.operation in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* entry_row =
            Queries.CreateRegistryEntry.execute db
              {
                kind = Entry_kind.to_string request.kind;
                name = Entry_name.to_string request.name;
                description = request.description;
                created_by = User_id.to_int64 request.author_id;
              }
          in
          let+ version_row =
            Queries.CreateRegistryEntryVersion.execute db
              {
                entry_id = entry_row.id;
                version_number = 1l;
                content = Entry_content.to_string request.content;
                content_hash = Entry_content.hash request.content;
                format = Entry_format.to_string request.format;
                message = request.message;
                author_id = User_id.to_int64 request.author_id;
              }
          in
          (entry_row, version_row))
      |> App_effect.map_error entry_conflict
    in
    let* entry_row, version_row = transaction in
    let* entry = App_effect.of_result (decode_entry ~operation entry_row) in
    let+ version = App_effect.of_result (decode_version ~operation version_row) in
    (entry, version)
  in
  let find entry_id =
    Database.execute_first database Queries.GetRegistryEntry.query
      { id = Entry_id.to_int64 entry_id }
      ~decode:(decode_entry ~operation:Queries.GetRegistryEntry.operation)
  in
  let list (filter : Entry_filter.t) =
    let params : Queries.ListRegistryEntries.params =
      {
        kind = Option.map Entry_kind.to_string filter.kind;
        tag = Option.map Tag_name.to_string filter.tag;
        query = filter.query;
        entry_limit = Pagination.limit filter.pagination;
        entry_offset = Pagination.offset filter.pagination;
      }
    in
    Database.execute_list database Queries.ListRegistryEntries.query params
      ~decode:(decode_entry ~operation:Queries.ListRegistryEntries.operation)
  in
  let update_description entry_id description =
    Database.execute_first database Queries.UpdateRegistryEntryDescription.query
      { description; id = Entry_id.to_int64 entry_id }
      ~decode:(decode_entry ~operation:Queries.UpdateRegistryEntryDescription.operation)
  in
  let delete entry_id =
    Database.execute database Queries.DeleteRegistryEntry.query
      { id = Entry_id.to_int64 entry_id }
  in
  let list_versions entry_id =
    Database.execute_list database Queries.ListRegistryEntryVersions.query
      { entry_id = Entry_id.to_int64 entry_id }
      ~decode:(decode_version ~operation:Queries.ListRegistryEntryVersions.operation)
  in
  let find_version entry_id number =
    Database.execute_first database Queries.GetRegistryEntryVersion.query
      { entry_id = Entry_id.to_int64 entry_id; version_number = Int32.of_int number }
      ~decode:(decode_version ~operation:Queries.GetRegistryEntryVersion.operation)
  in
  let save (request : Entry_port.save) =
    let append db ~previous_number =
      let open Lwt_result.Syntax in
      let+ row =
        Queries.CreateRegistryEntryVersion.execute db
          {
            entry_id = Entry_id.to_int64 request.entry_id;
            version_number = Int32.succ previous_number;
            content = Entry_content.to_string request.content;
            content_hash = Entry_content.hash request.content;
            format = Entry_format.to_string request.format;
            message = request.message;
            author_id = User_id.to_int64 request.author_id;
          }
      in
      Raw_saved (row, true)
    in
    let transaction =
      Database.with_transaction ~operation:Queries.CreateRegistryEntryVersion.operation
        database (fun db ->
          let open Lwt_result.Syntax in
          let* locked =
            Queries.GetRegistryEntryForUpdate.execute db
              { id = Entry_id.to_int64 request.entry_id }
          in
          match locked with
          | [] -> Lwt_result.return Raw_missing
          | _ :: _ -> (
              let* versions =
                Queries.ListRegistryEntryVersions.execute db
                  { entry_id = Entry_id.to_int64 request.entry_id }
              in
              match versions with
              | [] -> append db ~previous_number:0l
              | (latest : Queries.registry_entry_version_row) :: _ ->
                  let current = Int32.to_int latest.version_number in
                  let stale =
                    match request.base_version with
                    | Some base -> base <> current
                    | None -> false
                  in
                  if stale then Lwt_result.return (Raw_stale current)
                  else if
                    String.equal latest.content_hash
                      (Entry_content.hash request.content)
                  then Lwt_result.return (Raw_saved (latest, false))
                  else append db ~previous_number:latest.version_number))
    in
    let* outcome = transaction in
    match outcome with
    | Raw_missing -> App_effect.return Entry_port.Entry_missing
    | Raw_stale current -> App_effect.return (Entry_port.Stale current)
    | Raw_saved (row, created) ->
        let operation = Queries.CreateRegistryEntryVersion.operation in
        App_effect.map
          (fun version -> Entry_port.Saved { version; created })
          (App_effect.of_result (decode_version ~operation row))
  in
  let resolve entry_id tag =
    match tag with
    | Some tag ->
        Database.execute_first database Queries.ResolveRegistryEntryVersion.query
          { entry_id = Entry_id.to_int64 entry_id; tag = Tag_name.to_string tag }
          ~decode:
            (decode_version ~operation:Queries.ResolveRegistryEntryVersion.operation)
    | None -> (
        let+ versions = list_versions entry_id in
        match versions with [] -> None | version :: _ -> Some version)
  in
  let list_assignments entry_id =
    Database.execute_list database Queries.ListRegistryEntryTags.query
      { entry_id = Entry_id.to_int64 entry_id }
      ~decode:(decode_assignment ~operation:Queries.ListRegistryEntryTags.operation)
  in
  let assign entry_id tag version_id author =
    Database.execute database Queries.AssignRegistryEntryTag.query
      {
        entry_id = Entry_id.to_int64 entry_id;
        tag = Tag_name.to_string tag;
        version_id;
        assigned_by = User_id.to_int64 author;
      }
  in
  let unassign entry_id tag =
    Database.execute database Queries.UnassignRegistryEntryTag.query
      { entry_id = Entry_id.to_int64 entry_id; tag = Tag_name.to_string tag }
  in
  let list_tags () =
    Database.execute_list database Queries.ListRegistryTags.query ()
      ~decode:(fun (row : Queries.ListRegistryTags.row) ->
        Stored_value.parse ~operation:Queries.ListRegistryTags.operation ~field:"tag"
          Tag_name.parse row.tag)
  in
  let delete_tag tag =
    Database.execute database Queries.DeleteRegistryTag.query
      { tag = Tag_name.to_string tag }
  in
  {
    create;
    find;
    list;
    update_description;
    delete;
    list_versions;
    find_version;
    save;
    resolve;
    list_assignments;
    assign;
    unassign;
    list_tags;
    delete_tag;
  }
