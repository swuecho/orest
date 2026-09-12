type article_record = {
  mutable article : Realworld_article.t;
  mutable favorited_by : User_id.t list;
}

type registry_version_record = {
  id : int64;
  entry_id : int64;
  number : int;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  author_id : User_id.t;
  created_at : Ptime.t;
}

type registry_entry_record = {
  entry : Entry.t;
  mutable versions : registry_version_record list;  (** newest first *)
  mutable assignments : (Tag_name.t * int64 * User_id.t * Ptime.t) list;
}

type registry_team = {
  id : int64;
  slug : Team_slug.t;
  mutable name : string;
  is_personal : bool;
  created_by : int64;
  created_at : Ptime.t;
  mutable team_members : (int64 * Team_role.t) list;
}

type registry_project = {
  id : int64;
  team_id : int64;
  slug : Project_slug.t;
  mutable name : string;
  mutable description : string option;
  created_by : int64;
  created_at : Ptime.t;
  mutable project_members : (int64 * Team_role.t) list;
  mutable project_tags : Project_tag.t list;
}

type registry_workspace = {
  mutable teams : registry_team list;
  mutable projects : registry_project list;
}

type store = {
  todos : (int64, Todo.t) Hashtbl.t;
  users : (int64, Realworld_user.login_record) Hashtbl.t;
  mutable follows : (int64 * int64) list;  (** follower, followed *)
  articles : (string, article_record) Hashtbl.t;  (** keyed by slug *)
  comments : (int64, Realworld_comment.t) Hashtbl.t;
  registry_entries : (int64, registry_entry_record) Hashtbl.t;
  mutable registry_activity : Activity.t list;
  mutable registry_comments : Entry_comment.t list;
  mutable registry_owners : (int64 * int64) list;
  mutable registry_watchers : (int64 * int64) list;
  mutable registry_stars : (int64 * int64) list;
  workspace : registry_workspace;
  mutable next_id : int64;
  mutable ticks : int;
}

let ok value = App_effect.return value

let fresh_id store =
  store.next_id <- Int64.succ store.next_id;
  store.next_id

(* A monotonic clock, one second per event, keeps "newest first" ordering deterministic. *)
let now store =
  store.ticks <- store.ticks + 1;
  Option.get (Ptime.of_float_s (float_of_int store.ticks))

let same_username left right =
  String.equal (Username.to_string left) (Username.to_string right)

let find_user store id =
  Hashtbl.find_opt store.users (User_id.to_int64 id)
  |> Option.map (fun (record : Realworld_user.login_record) -> record.user)

let find_user_by store predicate =
  Hashtbl.fold
    (fun _ (record : Realworld_user.login_record) found ->
      match found with
      | Some _ -> found
      | None -> if predicate record.user then Some record.user else None)
    store.users None

let find_user_by_username store username =
  find_user_by store (fun (user : Realworld_user.t) ->
      same_username user.username username)

let user_summary_of store user_id : User_summary.t option =
  find_user store user_id
  |> Option.map (fun (user : Realworld_user.t) ->
         User_summary.
           { id = user.id; username = user.username; image = user.image })

let follows store ~follower ~followed =
  List.mem (User_id.to_int64 follower, User_id.to_int64 followed) store.follows

let profile_view store ~viewer_id (user : Realworld_user.t) : Realworld_profile_view.t =
  {
    profile =
      { id = user.id; username = user.username; bio = user.bio; image = user.image };
    following =
      (match viewer_id with
      | None -> false
      | Some viewer -> follows store ~follower:viewer ~followed:user.id);
  }

let todos store : Todo_repository.t =
  {
    list =
      (fun () ->
        Hashtbl.fold (fun _ todo acc -> todo :: acc) store.todos []
        |> List.sort (fun (a : Todo.t) (b : Todo.t) -> Int64.compare a.id b.id)
        |> ok);
    find = (fun id -> Hashtbl.find_opt store.todos id |> ok);
    create =
      (fun (create : Todo.create) ->
        let id = fresh_id store in
        let todo : Todo.t =
          {
            id;
            title = create.title;
            completed = create.completed;
            order = create.order;
          }
        in
        Hashtbl.replace store.todos id todo;
        ok todo);
    patch =
      (fun id (patch : Todo.patch) ->
        match Hashtbl.find_opt store.todos id with
        | None -> ok None
        | Some todo ->
            let todo =
              {
                todo with
                title = Option.value patch.title ~default:todo.title;
                completed = Option.value patch.completed ~default:todo.completed;
                order = Option.value patch.order ~default:todo.order;
              }
            in
            Hashtbl.replace store.todos id todo;
            ok (Some todo));
    delete =
      (fun id ->
        Hashtbl.remove store.todos id;
        ok ());
    delete_all =
      (fun () ->
        Hashtbl.reset store.todos;
        ok ());
  }

let users store : Realworld_user_port.t =
  {
    create =
      (fun ~email ~username ~password_hash ->
        let id = User_id.of_int64 (fresh_id store) in
        let user : Realworld_user.t =
          { id; email; username; bio = None; image = None }
        in
        Hashtbl.replace store.users (User_id.to_int64 id) { user; password_hash };
        ok user);
    by_email =
      (fun email ->
        Hashtbl.fold
          (fun _ (record : Realworld_user.login_record) found ->
            match found with
            | Some _ -> found
            | None ->
                if
                  String.equal
                    (Email.to_string record.user.email)
                    (Email.to_string email)
                then Some record
                else None)
          store.users None
        |> ok);
    by_id = (fun id -> find_user store id |> ok);
    update =
      (fun id (update : Realworld_user.update) ->
        match Hashtbl.find_opt store.users (User_id.to_int64 id) with
        | None -> ok None
        | Some record ->
            let user = record.user in
            let user : Realworld_user.t =
              {
                user with
                email = Option.value update.email ~default:user.email;
                username = Option.value update.username ~default:user.username;
                bio = Option.value update.bio ~default:user.bio;
                image = Option.value update.image ~default:user.image;
              }
            in
            let record : Realworld_user.login_record =
              {
                user;
                password_hash =
                  Option.value update.password_hash ~default:record.password_hash;
              }
            in
            Hashtbl.replace store.users (User_id.to_int64 id) record;
            ok (Some user));
  }

let profiles store : Realworld_profile_port.t =
  let set_follow ~follower_id username present =
    (match find_user_by_username store username with
    | None -> ()
    | Some (user : Realworld_user.t) ->
        let pair = (User_id.to_int64 follower_id, User_id.to_int64 user.id) in
        let without = List.filter (fun existing -> existing <> pair) store.follows in
        store.follows <- (if present then pair :: without else without));
    ok ()
  in
  {
    get =
      (fun ~viewer_id username ->
        find_user_by_username store username
        |> Option.map (profile_view store ~viewer_id)
        |> ok);
    follow = (fun ~follower_id username -> set_follow ~follower_id username true);
    unfollow = (fun ~follower_id username -> set_follow ~follower_id username false);
  }

let article_view store ~viewer_id record : Realworld_article_view.t option =
  find_user store record.article.author_id
  |> Option.map (fun author ->
      {
        Realworld_article_view.article =
          {
            record.article with
            favorites_count = Int64.of_int (List.length record.favorited_by);
          };
        author = profile_view store ~viewer_id author;
        favorited =
          (match viewer_id with
          | None -> false
          | Some viewer -> List.exists (User_id.equal viewer) record.favorited_by);
      })

let newest_first records =
  List.sort
    (fun left right -> Ptime.compare right.article.created_at left.article.created_at)
    records

let page pagination records =
  let offset = Int32.to_int (Pagination.offset pagination) in
  let limit = Int32.to_int (Pagination.limit pagination) in
  List.filteri (fun index _ -> index >= offset && index < offset + limit) records

let select store predicate =
  Hashtbl.fold
    (fun _ record acc -> if predicate record then record :: acc else acc)
    store.articles []
  |> newest_first

let article_page store ~viewer_id pagination records =
  ( page pagination records |> List.filter_map (article_view store ~viewer_id),
    Int64.of_int (List.length records) )

let owned_by author_id record = User_id.equal record.article.author_id author_id

let articles store : Realworld_article_port.t =
  let find slug = Hashtbl.find_opt store.articles (Slug.to_string slug) in
  let set_favorite ~user_id ~slug present =
    (match find slug with
    | None -> ()
    | Some record ->
        let without =
          List.filter (fun id -> not (User_id.equal id user_id)) record.favorited_by
        in
        record.favorited_by <- (if present then user_id :: without else without));
    ok ()
  in
  {
    create =
      (fun ~author_id ~slug (article : Realworld_article.create) ->
        if Option.is_some (find slug) then App_effect.fail (App_error.Conflict "slug")
        else
          let id = Article_id.of_int64 (fresh_id store) in
          let created_at = now store in
          let record =
            {
              article =
                {
                  id;
                  slug;
                  title = article.title;
                  description = article.description;
                  body = article.body;
                  tag_list = article.tag_list;
                  created_at;
                  updated_at = created_at;
                  favorites_count = 0L;
                  author_id;
                };
              favorited_by = [];
            }
          in
          Hashtbl.replace store.articles (Slug.to_string slug) record;
          ok id);
    get =
      (fun ~viewer_id slug ->
        Option.bind (find slug) (article_view store ~viewer_id) |> ok);
    list =
      (fun ~viewer_id (filters : Realworld_article.filters) ->
        let matches record =
          let article = record.article in
          let by_author =
            match filters.author with
            | None -> true
            | Some username -> (
                match find_user store article.author_id with
                | Some (author : Realworld_user.t) ->
                    same_username author.username username
                | None -> false)
          in
          let by_tag =
            match filters.tag with
            | None -> true
            | Some tag ->
                List.exists (fun t -> Article_tag.compare t tag = 0) article.tag_list
          in
          let by_favorite =
            match filters.favorited_by with
            | None -> true
            | Some username -> (
                match find_user_by_username store username with
                | Some (user : Realworld_user.t) ->
                    List.exists (User_id.equal user.id) record.favorited_by
                | None -> false)
          in
          by_author && by_tag && by_favorite
        in
        select store matches |> article_page store ~viewer_id filters.pagination |> ok);
    feed =
      (fun ~viewer_id pagination ->
        select store (fun record ->
            follows store ~follower:viewer_id ~followed:record.article.author_id)
        |> article_page store ~viewer_id:(Some viewer_id) pagination
        |> ok);
    update =
      (fun ~author_id ~slug ~new_slug (update : Realworld_article.update) ->
        match find slug with
        | Some record when owned_by author_id record ->
            let target = Option.value new_slug ~default:slug in
            let moved =
              not (String.equal (Slug.to_string target) (Slug.to_string slug))
            in
            if moved && Option.is_some (find target) then
              App_effect.fail (App_error.Conflict "slug")
            else begin
              let article = record.article in
              record.article <-
                {
                  article with
                  slug = target;
                  title = Option.value update.title ~default:article.title;
                  description =
                    Option.value update.description ~default:article.description;
                  body = Option.value update.body ~default:article.body;
                  tag_list = Option.value update.tag_list ~default:article.tag_list;
                  updated_at = now store;
                };
              Hashtbl.remove store.articles (Slug.to_string slug);
              Hashtbl.replace store.articles (Slug.to_string target) record;
              ok (Realworld_article_port.Updated target)
            end
        | _ -> ok Realworld_article_port.Not_found);
    delete =
      (fun ~author_id ~slug ->
        (match find slug with
        | Some record when owned_by author_id record ->
            Hashtbl.remove store.articles (Slug.to_string slug);
            Hashtbl.filter_map_inplace
              (fun _ (comment : Realworld_comment.t) ->
                if Article_id.equal comment.article_id record.article.id then None
                else Some comment)
              store.comments
        | _ -> ());
        ok ());
    favorite = (fun ~user_id ~slug -> set_favorite ~user_id ~slug true);
    unfavorite = (fun ~user_id ~slug -> set_favorite ~user_id ~slug false);
  }

let comment_view store ~viewer_id (comment : Realworld_comment.t) :
    Realworld_comment_view.t option =
  find_user store comment.author_id
  |> Option.map (fun author ->
      { Realworld_comment_view.comment; author = profile_view store ~viewer_id author })

let comments store : Realworld_comment_port.t =
  let find_article slug = Hashtbl.find_opt store.articles (Slug.to_string slug) in
  {
    create =
      (fun ~author_id ~slug ~body ->
        match find_article slug with
        | None -> App_effect.fail (App_error.Not_found "article")
        | Some record ->
            let id = Comment_id.of_int64 (fresh_id store) in
            let created_at = now store in
            let comment : Realworld_comment.t =
              {
                id;
                article_id = record.article.id;
                author_id;
                body;
                created_at;
                updated_at = created_at;
              }
            in
            Hashtbl.replace store.comments (Comment_id.to_int64 id) comment;
            ok id);
    get =
      (fun ~viewer_id id ->
        Option.bind
          (Hashtbl.find_opt store.comments (Comment_id.to_int64 id))
          (comment_view store ~viewer_id)
        |> ok);
    list =
      (fun ~viewer_id ~slug ->
        match find_article slug with
        | None -> ok []
        | Some record ->
            Hashtbl.fold
              (fun _ (comment : Realworld_comment.t) acc ->
                if Article_id.equal comment.article_id record.article.id then
                  comment :: acc
                else acc)
              store.comments []
            |> List.sort (fun (a : Realworld_comment.t) (b : Realworld_comment.t) ->
                Int64.compare (Comment_id.to_int64 a.id) (Comment_id.to_int64 b.id))
            |> List.filter_map (comment_view store ~viewer_id)
            |> ok);
    delete =
      (fun ~author_id ~id ->
        (match Hashtbl.find_opt store.comments (Comment_id.to_int64 id) with
        | Some (comment : Realworld_comment.t)
          when User_id.equal comment.author_id author_id ->
            Hashtbl.remove store.comments (Comment_id.to_int64 id)
        | _ -> ());
        ok ());
  }

let tags store : Realworld_tag_port.t =
  {
    list =
      (fun () ->
        Hashtbl.fold
          (fun _ record acc ->
            List.map Article_tag.to_string record.article.tag_list @ acc)
          store.articles []
        |> List.sort_uniq String.compare |> ok);
  }

let entries store : Entry_port.t =
  let domain_version (version : registry_version_record) : Entry_version.t =
    {
      id = version.id;
      entry_id = Entry_id.of_int64 version.entry_id;
      number = version.number;
      content = version.content;
      format = version.format;
      message = version.message;
      author_id = version.author_id;
      created_at = version.created_at;
    }
  in
  let find_record id = Hashtbl.find_opt store.registry_entries (Entry_id.to_int64 id) in
  let version_by_id record id =
    List.find_opt
      (fun (version : registry_version_record) -> Int64.equal version.id id)
      record.versions
  in
  let assignment_of record (tag, version_id, assigned_by, assigned_at) =
    Option.map
      (fun version ->
        ({ tag; version_id; version_number = version.number; assigned_by; assigned_at }
          : Tag_assignment.t))
      (version_by_id record version_id)
  in
  let newest record = match record.versions with [] -> None | v :: _ -> Some v in
  let emit ~project ~entry ~actor ~verb ~summary ~metadata =
    let activity : Activity.t =
      {
        id = fresh_id store;
        project_id = project;
        entry_id = entry;
        actor_id = actor;
        verb;
        summary;
        metadata;
        created_at = now store;
      }
    in
    store.registry_activity <- activity :: store.registry_activity
  in
  let create (request : Entry_port.new_entry) =
    let duplicate =
      Hashtbl.fold
        (fun _ record found ->
          found
          || Project_id.equal record.entry.project_id request.project_id
             && Entry_kind.equal record.entry.kind request.kind
             && Entry_name.equal record.entry.name request.name)
        store.registry_entries false
    in
    if duplicate then App_effect.fail (App_error.Conflict "entry")
    else begin
      let entry_id = fresh_id store in
      let created_at = now store in
      let entry : Entry.t =
        {
          id = Entry_id.of_int64 entry_id;
          project_id = request.project_id;
          kind = request.kind;
          name = request.name;
          description = request.description;
          visibility = Entry_visibility.default;
          status = Entry_status.default;
          archived_at = None;
          created_by = request.author_id;
          created_at;
          updated_at = created_at;
        }
      in
      let version : registry_version_record =
        {
          id = fresh_id store;
          entry_id;
          number = 1;
          content = request.content;
          format = request.format;
          message = request.message;
          author_id = request.author_id;
          created_at;
        }
      in
      Hashtbl.replace store.registry_entries entry_id
        { entry; versions = [ version ]; assignments = [] };
      store.registry_owners <-
        (entry_id, User_id.to_int64 request.author_id) :: store.registry_owners;
      emit ~project:request.project_id
        ~entry:(Some (Entry_id.of_int64 entry_id))
        ~actor:(Some request.author_id) ~verb:"entry.created"
        ~summary:
          (Printf.sprintf "Created %s %s"
             (Entry_kind.to_string request.kind)
             (Entry_name.to_string request.name))
        ~metadata:"{}";
      ok (entry, domain_version version)
    end
  in
  let find id = Option.map (fun record -> record.entry) (find_record id) |> ok in
  let list (filter : Entry_filter.t) =
    let matches record =
      let entry = record.entry in
      let by_project = Project_id.equal entry.project_id filter.project_id in
      let by_status =
        match filter.status with
        | None -> true
        | Some status -> Entry_status.equal entry.status status
      in
      let by_starred =
        match filter.starred_by with
        | None -> true
        | Some user ->
            List.mem
              (Entry_id.to_int64 entry.id, User_id.to_int64 user)
              store.registry_stars
      in
      let by_kind =
        match filter.kind with
        | None -> true
        | Some kind -> Entry_kind.equal entry.kind kind
      in
      let by_tag =
        match filter.tag with
        | None -> true
        | Some tag ->
            List.exists
              (fun (name, _, _, _) -> Tag_name.equal name tag)
              record.assignments
      in
      let by_query =
        match filter.query with
        | None -> true
        | Some query ->
            let needle = String.lowercase_ascii query in
            let haystack = String.lowercase_ascii (Entry_name.to_string entry.name) in
            let n = String.length needle in
            let rec contains index =
              index + n <= String.length haystack
              && (String.sub haystack index n = needle || contains (index + 1))
            in
            n = 0 || contains 0
      in
      by_project && by_status && by_starred && by_kind && by_tag && by_query
    in
    Hashtbl.fold
      (fun _ record acc -> if matches record then record.entry :: acc else acc)
      store.registry_entries []
    |> List.sort (fun (a : Entry.t) (b : Entry.t) ->
        let by_kind =
          String.compare (Entry_kind.to_string a.kind) (Entry_kind.to_string b.kind)
        in
        if by_kind <> 0 then by_kind
        else String.compare (Entry_name.to_string a.name) (Entry_name.to_string b.name))
    |> page filter.pagination |> ok
  in
  let update_metadata id actor (update : Entry_port.metadata_update) =
    match find_record id with
    | None -> ok None
    | Some record ->
        let tick = now store in
        let archived_at =
          match update.status with
          | Entry_status.Archived ->
              Some (Option.value record.entry.archived_at ~default:tick)
          | Entry_status.Active -> None
        in
        let entry =
          {
            record.entry with
            description = update.description;
            visibility = update.visibility;
            status = update.status;
            archived_at;
            updated_at = tick;
          }
        in
        Hashtbl.replace store.registry_entries (Entry_id.to_int64 id)
          { record with entry };
        emit ~project:entry.project_id ~entry:(Some id) ~actor:(Some actor)
          ~verb:
            (match update.status with
            | Entry_status.Archived -> "entry.archived"
            | Entry_status.Active -> "entry.updated")
          ~summary:"Updated entry details" ~metadata:"{}";
        ok (Some entry)
  in
  let delete id =
    Hashtbl.remove store.registry_entries (Entry_id.to_int64 id);
    ok ()
  in
  let list_versions id =
    match find_record id with
    | None -> ok []
    | Some record -> ok (List.map domain_version record.versions)
  in
  let find_version id number =
    match find_record id with
    | None -> ok None
    | Some record ->
        List.find_opt (fun version -> version.number = number) record.versions
        |> Option.map domain_version |> ok
  in
  let save (request : Entry_port.save) =
    match find_record request.entry_id with
    | None -> ok Entry_port.Entry_missing
    | Some record -> (
        match newest record with
        | None -> ok Entry_port.Entry_missing
        | Some latest ->
            let stale =
              match request.base_version with
              | Some base -> base <> latest.number
              | None -> false
            in
            if stale then ok (Entry_port.Stale latest.number)
            else if
              String.equal
                (Entry_content.hash latest.content)
                (Entry_content.hash request.content)
            then
              ok (Entry_port.Saved { version = domain_version latest; created = false })
            else begin
              let created_at = now store in
              let version : registry_version_record =
                {
                  id = fresh_id store;
                  entry_id = Entry_id.to_int64 request.entry_id;
                  number = latest.number + 1;
                  content = request.content;
                  format = request.format;
                  message = request.message;
                  author_id = request.author_id;
                  created_at;
                }
              in
              record.versions <- version :: record.versions;
              Hashtbl.replace store.registry_entries
                (Entry_id.to_int64 request.entry_id)
                { record with entry = { record.entry with updated_at = created_at } };
              emit ~project:record.entry.project_id ~entry:(Some request.entry_id)
                ~actor:(Some request.author_id) ~verb:"version.saved"
                ~summary:(Printf.sprintf "Saved version %d" version.number)
                ~metadata:"{}";
              ok (Entry_port.Saved { version = domain_version version; created = true })
            end)
  in
  let resolve id tag =
    match find_record id with
    | None -> ok None
    | Some record -> (
        match tag with
        | None -> ok (Option.map domain_version (newest record))
        | Some tag -> (
            match
              List.find_opt
                (fun (name, _, _, _) -> Tag_name.equal name tag)
                record.assignments
            with
            | None -> ok None
            | Some (_, version_id, _, _) ->
                Option.map domain_version (version_by_id record version_id) |> ok))
  in
  let list_assignments id =
    match find_record id with
    | None -> ok []
    | Some record -> List.filter_map (assignment_of record) record.assignments |> ok
  in
  let assign id tag version_id author =
    match find_record id with
    | None -> ok ()
    | Some record ->
        let without =
          List.filter
            (fun (name, _, _, _) -> not (Tag_name.equal name tag))
            record.assignments
        in
        record.assignments <- (tag, version_id, author, now store) :: without;
        emit ~project:record.entry.project_id ~entry:(Some id) ~actor:(Some author)
          ~verb:"tag.assigned"
          ~summary:(Printf.sprintf "Assigned tag \"%s\"" (Tag_name.to_string tag))
          ~metadata:"{}";
        ok ()
  in
  let unassign id tag author =
    match find_record id with
    | None -> ok ()
    | Some record ->
        record.assignments <-
          List.filter
            (fun (name, _, _, _) -> not (Tag_name.equal name tag))
            record.assignments;
        emit ~project:record.entry.project_id ~entry:(Some id) ~actor:(Some author)
          ~verb:"tag.unassigned"
          ~summary:(Printf.sprintf "Removed tag \"%s\"" (Tag_name.to_string tag))
          ~metadata:"{}";
        ok ()
  in
  let list_tags project_id =
    Hashtbl.fold
      (fun _ record acc ->
        if Project_id.equal record.entry.project_id project_id then
          List.map (fun (tag, _, _, _) -> tag) record.assignments @ acc
        else acc)
      store.registry_entries []
    |> List.sort_uniq Tag_name.compare
    |> ok
  in
  let delete_tag project_id tag =
    Hashtbl.iter
      (fun _ record ->
        if Project_id.equal record.entry.project_id project_id then
          record.assignments <-
            List.filter
              (fun (name, _, _, _) -> not (Tag_name.equal name tag))
              record.assignments)
      store.registry_entries;
    ok ()
  in
  let list_activity project entry pagination =
    let matches (activity : Activity.t) =
      Project_id.equal activity.project_id project
      &&
      match entry with
      | None -> true
      | Some id -> (
          match activity.entry_id with
          | Some entry_id -> Entry_id.equal entry_id id
          | None -> false)
    in
    ok (store.registry_activity |> List.filter matches |> page pagination)
  in
  let list_comments entry_id =
    ok
      (store.registry_comments
      |> List.filter (fun (comment : Entry_comment.t) ->
          Entry_id.equal comment.entry_id entry_id)
      |> List.sort (fun (left : Entry_comment.t) (right : Entry_comment.t) ->
          Int64.compare left.id right.id))
  in
  let create_comment (request : Entry_port.new_comment) =
    let comment : Entry_comment.t =
      {
        id = fresh_id store;
        entry_id = request.entry_id;
        version_number = request.version_number;
        parent_id = request.parent_id;
        author_id = request.author_id;
        body = request.body;
        created_at = now store;
        edited_at = None;
        resolved_at = None;
        resolved_by = None;
      }
    in
    store.registry_comments <- comment :: store.registry_comments;
    emit ~project:request.project_id ~entry:(Some request.entry_id)
      ~actor:(Some request.author_id) ~verb:"comment.created" ~summary:"Added a comment"
      ~metadata:"{}";
    ok comment
  in
  let find_comment id =
    ok
      (List.find_opt
         (fun (comment : Entry_comment.t) -> Int64.equal comment.id id)
         store.registry_comments)
  in
  let replace_comment id transform =
    match
      List.find_opt
        (fun (comment : Entry_comment.t) -> Int64.equal comment.id id)
        store.registry_comments
    with
    | None -> ok None
    | Some comment ->
        let updated = transform comment in
        store.registry_comments <-
          List.map
            (fun (existing : Entry_comment.t) ->
              if Int64.equal existing.id id then updated else existing)
            store.registry_comments;
        ok (Some updated)
  in
  let update_comment _entry_id id body =
    replace_comment id (fun comment ->
        { comment with body; edited_at = Some (now store) })
  in
  let delete_comment _entry_id id =
    store.registry_comments <-
      List.filter
        (fun (comment : Entry_comment.t) -> not (Int64.equal comment.id id))
        store.registry_comments;
    ok ()
  in
  let resolve_comment _entry_id id actor =
    replace_comment id (fun comment ->
        { comment with resolved_at = Some (now store); resolved_by = Some actor })
  in
  let unresolve_comment _entry_id id =
    replace_comment id (fun comment ->
        { comment with resolved_at = None; resolved_by = None })
  in
  let pairs_for entry_id pairs =
    let entry = Entry_id.to_int64 entry_id in
    List.filter_map
      (fun (stored_entry, user) ->
        if Int64.equal stored_entry entry then Some (User_id.of_int64 user) else None)
      pairs
  in
  let add_pair pairs entry_id user =
    let entry = Entry_id.to_int64 entry_id in
    let user_id = User_id.to_int64 user in
    if List.mem (entry, user_id) pairs then pairs else (entry, user_id) :: pairs
  in
  let remove_pair pairs entry_id user =
    let entry = Entry_id.to_int64 entry_id in
    let user_id = User_id.to_int64 user in
    List.filter (fun pair -> pair <> (entry, user_id)) pairs
  in
  let list_owners entry_id = ok (pairs_for entry_id store.registry_owners) in
  let owner_activity entry_id actor verb =
    match find_record entry_id with
    | Some record ->
        emit ~project:record.entry.project_id ~entry:(Some entry_id) ~actor:(Some actor)
          ~verb ~summary:"Changed the entry owners" ~metadata:"{}"
    | None -> ()
  in
  let add_owner entry_id user actor =
    store.registry_owners <- add_pair store.registry_owners entry_id user;
    owner_activity entry_id actor "owner.added";
    ok ()
  in
  let remove_owner entry_id user actor =
    store.registry_owners <- remove_pair store.registry_owners entry_id user;
    owner_activity entry_id actor "owner.removed";
    ok ()
  in
  let list_watchers entry_id = ok (pairs_for entry_id store.registry_watchers) in
  let watch entry_id user =
    store.registry_watchers <- add_pair store.registry_watchers entry_id user;
    ok ()
  in
  let unwatch entry_id user =
    store.registry_watchers <- remove_pair store.registry_watchers entry_id user;
    ok ()
  in
  let star entry_id user =
    store.registry_stars <- add_pair store.registry_stars entry_id user;
    ok ()
  in
  let unstar entry_id user =
    store.registry_stars <- remove_pair store.registry_stars entry_id user;
    ok ()
  in
  let is_starred entry_id user =
    ok
      (List.mem
         (Entry_id.to_int64 entry_id, User_id.to_int64 user)
         store.registry_stars)
  in
  let count_comments entry_id =
    ok
      (List.length
         (List.filter
            (fun (comment : Entry_comment.t) ->
              Entry_id.equal comment.entry_id entry_id)
            store.registry_comments))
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
    list_tags;
    delete_tag;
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

let workspace store : Workspace_port.t =
  let team_slug value =
    match Team_slug.parse value with Ok slug -> slug | Error _ -> assert false
  in
  let project_slug value =
    match Project_slug.parse value with Ok slug -> slug | Error _ -> assert false
  in
  let tag_name value =
    match Tag_name.parse value with Ok tag -> tag | Error _ -> assert false
  in
  let team_domain (team : registry_team) : Team.t =
    {
      id = Team_id.of_int64 team.id;
      slug = team.slug;
      name = team.name;
      is_personal = team.is_personal;
      created_by = User_id.of_int64 team.created_by;
      created_at = team.created_at;
    }
  in
  let project_domain (project : registry_project) : Project.t =
    {
      id = Project_id.of_int64 project.id;
      team_id = Team_id.of_int64 project.team_id;
      slug = project.slug;
      name = project.name;
      description = project.description;
      created_by = User_id.of_int64 project.created_by;
      created_at = project.created_at;
      archived_at = None;
    }
  in
  let find_team_record id =
    List.find_opt
      (fun (team : registry_team) -> Int64.equal team.id id)
      store.workspace.teams
  in
  let find_project_record id =
    List.find_opt
      (fun (project : registry_project) -> Int64.equal project.id id)
      store.workspace.projects
  in
  let effective_role (project : registry_project) user =
    let from_team =
      match find_team_record project.team_id with
      | Some team -> List.assoc_opt user team.team_members
      | None -> None
    in
    let from_project = List.assoc_opt user project.project_members in
    match (from_team, from_project) with
    | None, None -> None
    | Some role, None | None, Some role -> Some role
    | Some left, Some right -> Some (Team_role.max left right)
  in
  let visible_to user (project : registry_project) =
    Option.is_some (effective_role project user)
  in
  let ensure_default_project user_id =
    let user = User_id.to_int64 user_id in
    match
      List.find_opt (fun project -> visible_to user project) store.workspace.projects
    with
    | Some project -> ok (Project_id.of_int64 project.id)
    | None ->
        let created_at = now store in
        let team =
          {
            id = fresh_id store;
            slug = team_slug (Printf.sprintf "u-%Ld" user);
            name = "Personal";
            is_personal = true;
            created_by = user;
            created_at;
            team_members = [ (user, Team_role.Owner) ];
          }
        in
        store.workspace.teams <- team :: store.workspace.teams;
        let project_id = fresh_id store in
        let project =
          {
            id = project_id;
            team_id = team.id;
            slug = project_slug (Printf.sprintf "main-%Ld" user);
            name = "Main";
            description = None;
            created_by = user;
            created_at;
            project_members = [ (user, Team_role.Owner) ];
            project_tags =
              [
                {
                  project_id = Project_id.of_int64 project_id;
                  name = tag_name "dev";
                  display_name = None;
                  color = None;
                  protected = false;
                  position = 0;
                  created_by = Some (User_id.of_int64 user);
                  created_at;
                };
                {
                  project_id = Project_id.of_int64 project_id;
                  name = tag_name "prod";
                  display_name = None;
                  color = None;
                  protected = true;
                  position = 1;
                  created_by = Some (User_id.of_int64 user);
                  created_at;
                };
              ];
          }
        in
        store.workspace.projects <- project :: store.workspace.projects;
        ok (Project_id.of_int64 project_id)
  in
  let project_role user_id project_id =
    let user = User_id.to_int64 user_id in
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok None
    | Some project -> ok (effective_role project user)
  in
  let project_tag_protected project_id tag =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok false
    | Some project ->
        ok
          (List.exists
             (fun (row : Project_tag.t) -> Tag_name.equal row.name tag && row.protected)
             project.project_tags)
  in
  let create_team (request : Workspace_port.new_team) =
    let created_at = now store in
    let team =
      {
        id = fresh_id store;
        slug = request.slug;
        name = request.name;
        is_personal = false;
        created_by = User_id.to_int64 request.created_by;
        created_at;
        team_members = [ (User_id.to_int64 request.created_by, Team_role.Owner) ];
      }
    in
    store.workspace.teams <- team :: store.workspace.teams;
    ok (team_domain team)
  in
  let find_team team_id =
    ok (Option.map team_domain (find_team_record (Team_id.to_int64 team_id)))
  in
  let find_team_by_slug slug =
    ok
      (store.workspace.teams
      |> List.find_opt (fun (team : registry_team) -> Team_slug.equal team.slug slug)
      |> Option.map team_domain)
  in
  let list_teams_for_user user_id =
    let user = User_id.to_int64 user_id in
    ok
      (store.workspace.teams
      |> List.filter (fun (team : registry_team) ->
          List.mem_assoc user team.team_members)
      |> List.map team_domain)
  in
  let update_team team_id name =
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok None
    | Some team ->
        team.name <- name;
        ok (Some (team_domain team))
  in
  let delete_team team_id =
    let id = Team_id.to_int64 team_id in
    store.workspace.teams <-
      List.filter
        (fun (team : registry_team) -> not (Int64.equal team.id id))
        store.workspace.teams;
    store.workspace.projects <-
      List.filter
        (fun (project : registry_project) -> not (Int64.equal project.team_id id))
        store.workspace.projects;
    ok ()
  in
  let team_role user_id team_id =
    let user = User_id.to_int64 user_id in
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok None
    | Some team -> ok (List.assoc_opt user team.team_members)
  in
  let list_team_members team_id =
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok []
    | Some team ->
        ok
          (List.map
             (fun (user, role) : Team_member.t ->
               {
                 team_id = Team_id.of_int64 team.id;
                 user_id = User_id.of_int64 user;
                 role;
                 created_at = team.created_at;
               })
             team.team_members)
  in
  let list_team_users team_id =
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok []
    | Some team ->
        let ids = List.sort_uniq Int64.compare (List.map fst team.team_members) in
        ok (List.filter_map (user_summary_of store) (List.map User_id.of_int64 ids))
  in
  let upsert_team_member team_id user_id role =
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok ()
    | Some team ->
        let user = User_id.to_int64 user_id in
        team.team_members <-
          (user, role)
          :: List.filter
               (fun (existing, _) -> not (Int64.equal existing user))
               team.team_members;
        ok ()
  in
  let remove_team_member team_id user_id =
    match find_team_record (Team_id.to_int64 team_id) with
    | None -> ok ()
    | Some team ->
        let user = User_id.to_int64 user_id in
        team.team_members <-
          List.filter
            (fun (existing, _) -> not (Int64.equal existing user))
            team.team_members;
        ok ()
  in
  let create_project (request : Workspace_port.new_project) =
    let created_at = now store in
    let project =
      {
        id = fresh_id store;
        team_id = Team_id.to_int64 request.team_id;
        slug = request.slug;
        name = request.name;
        description = request.description;
        created_by = User_id.to_int64 request.created_by;
        created_at;
        project_members = [ (User_id.to_int64 request.created_by, Team_role.Owner) ];
        project_tags = [];
      }
    in
    store.workspace.projects <- project :: store.workspace.projects;
    ok (project_domain project)
  in
  let find_project project_id =
    ok
      (Option.map project_domain (find_project_record (Project_id.to_int64 project_id)))
  in
  let find_project_by_slug slug =
    ok
      (store.workspace.projects
      |> List.find_opt (fun (project : registry_project) ->
          Project_slug.equal project.slug slug)
      |> Option.map project_domain)
  in
  let list_projects_for_user user_id =
    let user = User_id.to_int64 user_id in
    ok
      (store.workspace.projects
      |> List.filter (fun project -> visible_to user project)
      |> List.map project_domain)
  in
  let update_project project_id (update : Workspace_port.project_update) =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok None
    | Some project ->
        project.name <- update.name;
        project.description <- update.description;
        ok (Some (project_domain project))
  in
  let delete_project project_id =
    let id = Project_id.to_int64 project_id in
    store.workspace.projects <-
      List.filter
        (fun (project : registry_project) -> not (Int64.equal project.id id))
        store.workspace.projects;
    ok ()
  in
  let list_project_members project_id =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok []
    | Some project ->
        ok
          (List.map
             (fun (user, role) : Project_member.t ->
               {
                 project_id = Project_id.of_int64 project.id;
                 user_id = User_id.of_int64 user;
                 role;
                 created_at = project.created_at;
               })
             project.project_members)
  in
  let list_project_users project_id =
    let id = Project_id.to_int64 project_id in
    let project_entry entry_id =
      match Hashtbl.find_opt store.registry_entries entry_id with
      | Some record -> Int64.equal (Project_id.to_int64 record.entry.project_id) id
      | None -> false
    in
    let member_ids =
      match find_project_record id with
      | None -> []
      | Some project -> List.map fst project.project_members
    in
    let entry_user_ids rows =
      List.filter_map
        (fun (entry_id, user) -> if project_entry entry_id then Some user else None)
        rows
    in
    let comment_ids =
      List.filter_map
        (fun (comment : Entry_comment.t) ->
          if project_entry (Entry_id.to_int64 comment.entry_id) then
            Some (User_id.to_int64 comment.author_id)
          else None)
        store.registry_comments
    in
    let ids =
      List.sort_uniq Int64.compare
        (member_ids
        @ entry_user_ids store.registry_owners
        @ entry_user_ids store.registry_watchers
        @ comment_ids)
    in
    ok (List.filter_map (user_summary_of store) (List.map User_id.of_int64 ids))
  in
  let upsert_project_member project_id user_id role =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok ()
    | Some project ->
        let user = User_id.to_int64 user_id in
        project.project_members <-
          (user, role)
          :: List.filter
               (fun (existing, _) -> not (Int64.equal existing user))
               project.project_members;
        ok ()
  in
  let remove_project_member project_id user_id =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok ()
    | Some project ->
        let user = User_id.to_int64 user_id in
        project.project_members <-
          List.filter
            (fun (existing, _) -> not (Int64.equal existing user))
            project.project_members;
        ok ()
  in
  let list_project_tags project_id =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok []
    | Some project ->
        ok
          (List.sort
             (fun (left : Project_tag.t) (right : Project_tag.t) ->
               let by_position = Int.compare left.position right.position in
               if by_position <> 0 then by_position
               else Tag_name.compare left.name right.name)
             project.project_tags)
  in
  let upsert_project_tag project_id tag (update : Workspace_port.tag_update) author =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok ()
    | Some project ->
        let created_at =
          match
            List.find_opt
              (fun (row : Project_tag.t) -> Tag_name.equal row.name tag)
              project.project_tags
          with
          | Some row -> row.created_at
          | None -> now store
        in
        let row : Project_tag.t =
          {
            project_id;
            name = tag;
            display_name = update.display_name;
            color = update.color;
            protected = update.protected;
            position = update.position;
            created_by = Some author;
            created_at;
          }
        in
        project.project_tags <-
          row
          :: List.filter
               (fun (existing : Project_tag.t) ->
                 not (Tag_name.equal existing.name tag))
               project.project_tags;
        ok ()
  in
  let delete_project_tag project_id tag =
    match find_project_record (Project_id.to_int64 project_id) with
    | None -> ok ()
    | Some project ->
        project.project_tags <-
          List.filter
            (fun (row : Project_tag.t) -> not (Tag_name.equal row.name tag))
            project.project_tags;
        ok ()
  in
  {
    ensure_default_project;
    project_role;
    project_tag_protected;
    create_team;
    find_team;
    find_team_by_slug;
    list_teams_for_user;
    update_team;
    delete_team;
    team_role;
    list_team_members;
    list_team_users;
    upsert_team_member;
    remove_team_member;
    create_project;
    find_project;
    find_project_by_slug;
    list_projects_for_user;
    update_project;
    delete_project;
    list_project_members;
    list_project_users;
    upsert_project_member;
    remove_project_member;
    list_project_tags;
    upsert_project_tag;
    delete_project_tag;
  }

let create () : App.ports =
  let store =
    {
      todos = Hashtbl.create 16;
      users = Hashtbl.create 16;
      follows = [];
      articles = Hashtbl.create 16;
      comments = Hashtbl.create 16;
      registry_entries = Hashtbl.create 16;
      registry_activity = [];
      registry_comments = [];
      registry_owners = [];
      registry_watchers = [];
      registry_stars = [];
      workspace = { teams = []; projects = [] };
      next_id = 0L;
      ticks = 0;
    }
  in
  {
    todos = todos store;
    users = users store;
    profiles = profiles store;
    articles = articles store;
    comments = comments store;
    tags = tags store;
    entries = entries store;
    workspace = workspace store;
  }

let with_todos update (ports : App.ports) = { ports with todos = update ports.todos }
let with_users update (ports : App.ports) = { ports with users = update ports.users }

let with_profiles update (ports : App.ports) =
  { ports with profiles = update ports.profiles }

let with_articles update (ports : App.ports) =
  { ports with articles = update ports.articles }

let with_comments update (ports : App.ports) =
  { ports with comments = update ports.comments }

let with_tags update (ports : App.ports) = { ports with tags = update ports.tags }

let with_entries update (ports : App.ports) =
  { ports with entries = update ports.entries }
