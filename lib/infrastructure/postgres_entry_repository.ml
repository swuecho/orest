(* PostgreSQL implementation of the registry port. The append-only save rule lives
   here: the entry row is locked, the newest version is compared by content hash, and
   a new version is inserted only when the content differs. *)

open App_effect.Syntax

type raw_save =
  | Raw_saved of Queries.create_registry_entry_version_row * bool
  | Raw_stale of int
  | Raw_missing

let decode_entry ~operation (row : Queries.create_registry_entry_row) :
    (Entry.t, App_error.t) result =
  let open Result.Syntax in
  let+ kind = Stored_value.parse ~operation ~field:"kind" Entry_kind.of_string row.kind
  and+ name = Stored_value.parse ~operation ~field:"name" Entry_name.parse row.name
  and+ visibility =
    Stored_value.parse ~operation ~field:"visibility" Entry_visibility.of_string
      row.visibility
  and+ status =
    Stored_value.parse ~operation ~field:"status" Entry_status.of_string row.status
  in
  ({
     id = Entry_id.of_int64 row.id;
     project_id = Project_id.of_int64 row.project_id;
     kind;
     name;
     description = row.description;
     visibility;
     status;
     archived_at = row.archived_at;
     created_by = User_id.of_int64 row.created_by;
     created_at = row.created_at;
     updated_at = row.updated_at;
   }
    : Entry.t)

let decode_version ~operation (row : Queries.create_registry_entry_version_row) :
    (Entry_version.t, App_error.t) result =
  let open Result.Syntax in
  let+ format =
    Stored_value.parse ~operation ~field:"format" Entry_format.of_string row.format
  in
  ({
     id = row.id;
     entry_id = Entry_id.of_int64 row.entry_id;
     number = row.version_number;
     content = Entry_content.of_string row.content;
     format;
     message = row.message;
     author_id = User_id.of_int64 row.author_id;
     created_at = row.created_at;
   }
    : Entry_version.t)

let decode_assignment ~operation (row : Queries.list_registry_entry_tags_row) :
    (Tag_assignment.t, App_error.t) result =
  let open Result.Syntax in
  let+ tag = Stored_value.parse ~operation ~field:"tag" Tag_name.parse row.tag in
  ({
     tag;
     version_id = row.version_id;
     version_number = row.version_number;
     assigned_by = User_id.of_int64 row.assigned_by;
     assigned_at = row.assigned_at;
   }
    : Tag_assignment.t)

let decode_activity (row : Queries.create_registry_activity_row) : Activity.t =
  {
    id = row.id;
    project_id = Project_id.of_int64 row.project_id;
    entry_id = Option.map Entry_id.of_int64 row.entry_id;
    actor_id = Option.map User_id.of_int64 row.actor_id;
    verb = row.verb;
    summary = row.summary;
    metadata = row.metadata;
    created_at = row.created_at;
  }

let decode_comment (row : Queries.create_registry_entry_comment_row) : Entry_comment.t =
  {
    id = row.id;
    entry_id = Entry_id.of_int64 row.entry_id;
    version_number = row.version_number;
    parent_id = row.parent_id;
    author_id = User_id.of_int64 row.author_id;
    body = row.body;
    created_at = row.created_at;
    edited_at = row.edited_at;
    resolved_at = row.resolved_at;
    resolved_by = Option.map User_id.of_int64 row.resolved_by;
  }

(** Appends an activity row on the same connection as the mutation it records. *)
let emit db ~project ~entry ~actor ~verb ~summary ~metadata =
  let open Lwt_result.Syntax in
  let+ _ =
    Qb_lwt.fetch_one db
      (Queries.create_registry_activity ~project_id:(Project_id.to_int64 project)
         ~entry_id:(Option.map Entry_id.to_int64 entry)
         ~actor_id:(Option.map User_id.to_int64 actor)
         ~verb ~summary ~metadata)
  in
  ()

let create (database : Database.t) : Entry_port.t =
  let entry_conflict =
    Postgres_error.known_conflict
      ~constraints:[ ("registry_entries_project_kind_name_key", "entry") ]
  in
  let create (request : Entry_port.new_entry) =
    let operation = "create_registry_entry" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* entry_row =
            Qb_lwt.fetch_one db
              (Queries.create_registry_entry
                 ~project_id:(Project_id.to_int64 request.project_id)
                 ~kind:(Entry_kind.to_string request.kind)
                 ~name:(Entry_name.to_string request.name)
                 ~description:request.description
                 ~created_by:(User_id.to_int64 request.author_id))
          in
          let* version_row =
            Qb_lwt.fetch_one db
              (Queries.create_registry_entry_version ~entry_id:entry_row.id
                 ~version_number:1
                 ~content:(Entry_content.to_string request.content)
                 ~content_hash:(Entry_content.hash request.content)
                 ~format:(Entry_format.to_string request.format)
                 ~message:request.message
                 ~author_id:(User_id.to_int64 request.author_id))
          in
          let* _ =
            Qb_lwt.execute db
              (Queries.add_registry_entry_owner ~entry_id:entry_row.id
                 ~user_id:(User_id.to_int64 request.author_id)
                 ~added_by:(Some (User_id.to_int64 request.author_id)))
          in
          let* _ =
            emit db ~project:request.project_id
              ~entry:(Some (Entry_id.of_int64 entry_row.id))
              ~actor:(Some request.author_id) ~verb:"entry.created"
              ~summary:
                (Printf.sprintf "Created %s %s"
                   (Entry_kind.to_string request.kind)
                   (Entry_name.to_string request.name))
              ~metadata:"{}"
          in
          Lwt_result.return (entry_row, version_row))
      |> App_effect.map_error entry_conflict
    in
    let* entry_row, version_row = transaction in
    let* entry = App_effect.of_result (decode_entry ~operation entry_row) in
    let+ version = App_effect.of_result (decode_version ~operation version_row) in
    (entry, version)
  in
  let find entry_id =
    Database.execute_first database
      (Queries.get_registry_entry ~id:(Entry_id.to_int64 entry_id))
      ~decode:(decode_entry ~operation:"get_registry_entry")
  in
  let list (filter : Entry_filter.t) =
    Database.execute_list database
      (Queries_by_hand.list_registry_entries
         ~project_id:(Project_id.to_int64 filter.project_id)
         ~kind:(Option.map Entry_kind.to_string filter.kind)
         ~tag:(Option.map Tag_name.to_string filter.tag)
         ~status:(Option.map Entry_status.to_string filter.status)
         ~starred_by:(Option.map User_id.to_int64 filter.starred_by)
         ~query:filter.query
         ~entry_limit:
           (Int64.of_int32
              (Pagination.Limit.to_int32 (Pagination.limit filter.pagination)))
         ~entry_offset:
           (Int64.of_int32
              (Pagination.Offset.to_int32 (Pagination.offset filter.pagination))))
      ~decode:(decode_entry ~operation:"list_registry_entries")
  in
  let update_metadata entry_id actor (update : Entry_port.metadata_update) =
    let operation = "update_registry_entry_metadata" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* rows =
            Qb_lwt.fetch_all db
              (Queries.update_registry_entry_metadata ~description:update.description
                 ~visibility:(Entry_visibility.to_string update.visibility)
                 ~status:(Entry_status.to_string update.status)
                 ~id:(Entry_id.to_int64 entry_id))
          in
          match rows with
          | [] -> Lwt_result.return None
          | (row : Queries.create_registry_entry_row) :: _ ->
              let+ _ =
                emit db
                  ~project:(Project_id.of_int64 row.project_id)
                  ~entry:(Some entry_id) ~actor:(Some actor)
                  ~verb:
                    (if String.equal row.status "archived" then "entry.archived"
                     else "entry.updated")
                  ~summary:"Updated entry details" ~metadata:"{}"
              in
              Some row)
    in
    let* row = transaction in
    match row with
    | None -> App_effect.return None
    | Some row ->
        let+ entry = App_effect.of_result (decode_entry ~operation row) in
        Some entry
  in
  let delete entry_id =
    Database.execute database
      (Queries.delete_registry_entry ~id:(Entry_id.to_int64 entry_id))
  in
  let list_versions entry_id =
    Database.execute_list database
      (Queries.list_registry_entry_versions ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(decode_version ~operation:"list_registry_entry_versions")
  in
  let find_version entry_id number =
    Database.execute_first database
      (Queries.get_registry_entry_version ~entry_id:(Entry_id.to_int64 entry_id)
         ~version_number:number)
      ~decode:(decode_version ~operation:"get_registry_entry_version")
  in
  let save (request : Entry_port.save) =
    let append db ~project_id ~previous_number =
      let open Lwt_result.Syntax in
      let* row =
        Qb_lwt.fetch_one db
          (Queries.create_registry_entry_version
             ~entry_id:(Entry_id.to_int64 request.entry_id)
             ~version_number:(previous_number + 1)
             ~content:(Entry_content.to_string request.content)
             ~content_hash:(Entry_content.hash request.content)
             ~format:(Entry_format.to_string request.format)
             ~message:request.message
             ~author_id:(User_id.to_int64 request.author_id))
      in
      let number = previous_number + 1 in
      let* _ =
        emit db ~project:project_id ~entry:(Some request.entry_id)
          ~actor:(Some request.author_id) ~verb:"version.saved"
          ~summary:(Printf.sprintf "Saved version %d" number)
          ~metadata:(Printf.sprintf {|{"version":%d}|} number)
      in
      Lwt_result.return (Raw_saved (row, true))
    in
    let transaction =
      Database.with_transaction ~operation:"create_registry_entry_version" database
        (fun db ->
          let open Lwt_result.Syntax in
          let* locked =
            Qb_lwt.fetch_all db
              (Queries.get_registry_entry_for_update
                 ~id:(Entry_id.to_int64 request.entry_id))
          in
          match locked with
          | [] -> Lwt_result.return Raw_missing
          | (locked_row : Queries.create_registry_entry_row) :: _ -> (
              let project_id = Project_id.of_int64 locked_row.project_id in
              let* versions =
                Qb_lwt.fetch_all db
                  (Queries.list_registry_entry_versions
                     ~entry_id:(Entry_id.to_int64 request.entry_id))
              in
              match versions with
              | [] -> append db ~project_id ~previous_number:0
              | (latest : Queries.create_registry_entry_version_row) :: _ ->
                  let current = latest.version_number in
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
                  else append db ~project_id ~previous_number:latest.version_number))
    in
    let* outcome = transaction in
    match outcome with
    | Raw_missing -> App_effect.return Entry_port.Entry_missing
    | Raw_stale current -> App_effect.return (Entry_port.Stale current)
    | Raw_saved (row, created) ->
        let operation = "create_registry_entry_version" in
        App_effect.map
          (fun version -> Entry_port.Saved { version; created })
          (App_effect.of_result (decode_version ~operation row))
  in
  let resolve entry_id tag =
    match tag with
    | Some tag ->
        Database.execute_first database
          (Queries.resolve_registry_entry_version ~entry_id:(Entry_id.to_int64 entry_id)
             ~tag:(Tag_name.to_string tag))
          ~decode:(decode_version ~operation:"resolve_registry_entry_version")
    | None -> (
        let+ versions = list_versions entry_id in
        match versions with [] -> None | version :: _ -> Some version)
  in
  let list_assignments entry_id =
    Database.execute_list database
      (Queries.list_registry_entry_tags ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(decode_assignment ~operation:"list_registry_entry_tags")
  in
  let assign entry_id tag version author =
    let operation = "assign_registry_entry_tag" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* entry =
            Qb_lwt.fetch_all db
              (Queries.get_registry_entry ~id:(Entry_id.to_int64 entry_id))
          in
          let* () =
            Qb_lwt.execute db
              (Queries.assign_registry_entry_tag ~entry_id:(Entry_id.to_int64 entry_id)
                 ~tag:(Tag_name.to_string tag) ~version_id:version.Entry_version.id
                 ~assigned_by:(User_id.to_int64 author))
          in
          match entry with
          | [] -> Lwt_result.return ()
          | (entry_row : Queries.create_registry_entry_row) :: _ ->
              let+ _ =
                emit db
                  ~project:(Project_id.of_int64 entry_row.project_id)
                  ~entry:(Some entry_id) ~actor:(Some author) ~verb:"tag.assigned"
                  ~summary:
                    (Printf.sprintf "Assigned tag \"%s\" to version %d"
                       (Tag_name.to_string tag) version.Entry_version.number)
                  ~metadata:"{}"
              in
              ())
    in
    transaction
  in
  let unassign entry_id tag author =
    let operation = "unassign_registry_entry_tag" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* entry =
            Qb_lwt.fetch_all db
              (Queries.get_registry_entry ~id:(Entry_id.to_int64 entry_id))
          in
          let* () =
            Qb_lwt.execute db
              (Queries.unassign_registry_entry_tag
                 ~entry_id:(Entry_id.to_int64 entry_id) ~tag:(Tag_name.to_string tag))
          in
          match entry with
          | [] -> Lwt_result.return ()
          | (entry_row : Queries.create_registry_entry_row) :: _ ->
              let+ _ =
                emit db
                  ~project:(Project_id.of_int64 entry_row.project_id)
                  ~entry:(Some entry_id) ~actor:(Some author) ~verb:"tag.unassigned"
                  ~summary:
                    (Printf.sprintf "Removed tag \"%s\"" (Tag_name.to_string tag))
                  ~metadata:"{}"
              in
              ())
    in
    transaction
  in
  let list_activity project_id entry_id pagination =
    let project = Project_id.to_int64 project_id in
    let activity_limit =
      Int64.of_int32 (Pagination.Limit.to_int32 (Pagination.limit pagination))
    in
    let activity_offset =
      Int64.of_int32 (Pagination.Offset.to_int32 (Pagination.offset pagination))
    in
    match entry_id with
    | None ->
        Database.execute_list database
          (Queries.list_project_activity ~project_id:project ~activity_limit
             ~activity_offset) ~decode:(fun row -> Ok (decode_activity row))
    | Some entry_id ->
        Database.execute_list database
          (Queries.list_entry_activity ~project_id:project
             ~entry_id:(Entry_id.to_int64 entry_id) ~activity_limit ~activity_offset)
          ~decode:(fun row -> Ok (decode_activity row))
  in
  let list_comments entry_id =
    Database.execute_list database
      (Queries.list_registry_entry_comments ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun row -> Ok (decode_comment row))
  in
  let create_comment (request : Entry_port.new_comment) =
    let operation = "create_registry_entry_comment" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* row =
            Qb_lwt.fetch_one db
              (Queries.create_registry_entry_comment
                 ~entry_id:(Entry_id.to_int64 request.entry_id)
                 ~version_number:request.version_number ~parent_id:request.parent_id
                 ~author_id:(User_id.to_int64 request.author_id)
                 ~body:request.body)
          in
          let* _ =
            emit db ~project:request.project_id ~entry:(Some request.entry_id)
              ~actor:(Some request.author_id) ~verb:"comment.created"
              ~summary:"Added a comment" ~metadata:"{}"
          in
          Lwt_result.return row)
    in
    let+ row = transaction in
    decode_comment row
  in
  let find_comment id =
    Database.execute_first database (Queries.get_registry_entry_comment ~id)
      ~decode:(fun row -> Ok (decode_comment row))
  in
  let update_comment entry_id id body =
    Database.execute_first database
      (Queries.update_registry_entry_comment ~body ~id
         ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun row -> Ok (decode_comment row))
  in
  let delete_comment entry_id id =
    Database.execute database
      (Queries.delete_registry_entry_comment ~id ~entry_id:(Entry_id.to_int64 entry_id))
  in
  let resolve_comment entry_id id actor =
    Database.execute_first database
      (Queries.resolve_registry_entry_comment
         ~resolved_by:(Some (User_id.to_int64 actor))
         ~id ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun row -> Ok (decode_comment row))
  in
  let unresolve_comment entry_id id =
    Database.execute_first database
      (Queries.unresolve_registry_entry_comment ~id
         ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun row -> Ok (decode_comment row))
  in
  let list_owners entry_id =
    Database.execute_list database
      (Queries.list_registry_entry_owners ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun user_id -> Ok (User_id.of_int64 user_id))
  in
  let change_owner ~verb entry_id user actor =
    let operation = "add_registry_entry_owner" in
    let transaction =
      Database.with_transaction ~operation database (fun db ->
          let open Lwt_result.Syntax in
          let* entry =
            Qb_lwt.fetch_all db
              (Queries.get_registry_entry ~id:(Entry_id.to_int64 entry_id))
          in
          let* () =
            match verb with
            | "owner.added" ->
                Qb_lwt.execute db
                  (Queries.add_registry_entry_owner
                     ~entry_id:(Entry_id.to_int64 entry_id)
                     ~user_id:(User_id.to_int64 user)
                     ~added_by:(Some (User_id.to_int64 actor)))
            | _ ->
                Qb_lwt.execute db
                  (Queries.remove_registry_entry_owner
                     ~entry_id:(Entry_id.to_int64 entry_id)
                     ~user_id:(User_id.to_int64 user))
          in
          match entry with
          | [] -> Lwt_result.return ()
          | (row : Queries.create_registry_entry_row) :: _ ->
              let+ _ =
                emit db
                  ~project:(Project_id.of_int64 row.project_id)
                  ~entry:(Some entry_id) ~actor:(Some actor) ~verb
                  ~summary:"Changed the entry owners" ~metadata:"{}"
              in
              ())
    in
    transaction
  in
  let add_owner entry_id user actor =
    change_owner ~verb:"owner.added" entry_id user actor
  in
  let remove_owner entry_id user actor =
    change_owner ~verb:"owner.removed" entry_id user actor
  in
  let list_watchers entry_id =
    Database.execute_list database
      (Queries.list_registry_entry_watchers ~entry_id:(Entry_id.to_int64 entry_id))
      ~decode:(fun user_id -> Ok (User_id.of_int64 user_id))
  in
  let watch entry_id user =
    Database.execute database
      (Queries.add_registry_entry_watcher ~entry_id:(Entry_id.to_int64 entry_id)
         ~user_id:(User_id.to_int64 user))
  in
  let unwatch entry_id user =
    Database.execute database
      (Queries.remove_registry_entry_watcher ~entry_id:(Entry_id.to_int64 entry_id)
         ~user_id:(User_id.to_int64 user))
  in
  let star entry_id user =
    Database.execute database
      (Queries.add_registry_entry_star ~entry_id:(Entry_id.to_int64 entry_id)
         ~user_id:(User_id.to_int64 user))
  in
  let unstar entry_id user =
    Database.execute database
      (Queries.remove_registry_entry_star ~entry_id:(Entry_id.to_int64 entry_id)
         ~user_id:(User_id.to_int64 user))
  in
  let is_starred entry_id user =
    let+ row =
      Database.execute_first database
        (Queries_by_hand.is_registry_entry_starred
           ~entry_id:(Entry_id.to_int64 entry_id) ~user_id:(User_id.to_int64 user))
        ~decode:(fun starred -> Ok starred)
    in
    Option.value row ~default:false
  in
  let count_comments entry_id =
    let+ row =
      Database.execute_first database
        (Queries.count_registry_entry_comments ~entry_id:(Entry_id.to_int64 entry_id))
        ~decode:(fun count -> Ok (Int64.to_int count))
    in
    Option.value row ~default:0
  in
  {
    create;
    find;
    list;
    update_metadata;
    delete;
    list_versions;
    find_version;
    save;
    resolve;
    list_assignments;
    assign;
    unassign;
    list_activity;
    list_comments;
    create_comment;
    find_comment;
    update_comment;
    delete_comment;
    resolve_comment;
    unresolve_comment;
    list_owners;
    add_owner;
    remove_owner;
    list_watchers;
    watch;
    unwatch;
    star;
    unstar;
    is_starred;
    count_comments;
  }
