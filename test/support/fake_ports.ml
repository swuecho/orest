type article_record = {
  mutable article : Realworld_article.t;
  mutable favorited_by : User_id.t list;
}

type store = {
  todos : (int64, Todo.t) Hashtbl.t;
  users : (int64, Realworld_user.login_record) Hashtbl.t;
  mutable follows : (int64 * int64) list;  (** follower, followed *)
  articles : (string, article_record) Hashtbl.t;  (** keyed by slug *)
  comments : (int64, Realworld_comment.t) Hashtbl.t;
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

let create () : App.ports =
  let store =
    {
      todos = Hashtbl.create 16;
      users = Hashtbl.create 16;
      follows = [];
      articles = Hashtbl.create 16;
      comments = Hashtbl.create 16;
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
