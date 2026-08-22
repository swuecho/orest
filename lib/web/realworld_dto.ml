type login_user = { email : string; password : string } [@@deriving of_yojson]
type login_request = { user : login_user } [@@deriving of_yojson]

type new_user = { username : string; email : string; password : string }
[@@deriving of_yojson]
type registration_request = { user : new_user } [@@deriving of_yojson]

type nullable_string =
  | Absent
  | Present of string option

let nullable_string_of_yojson = function
  | `Null -> Ok (Present None)
  | `String "" -> Ok (Present None)
  | `String value -> Ok (Present (Some value))
  | _ -> Error "expected a string or null"

type update_user =
  { email : string option [@default None];
    username : string option [@default None];
    password : string option [@default None];
    bio : nullable_string [@default Absent];
    image : nullable_string [@default Absent] }
[@@deriving of_yojson]
type update_user_request = { user : update_user } [@@deriving of_yojson]

type new_article =
  { title : string;
    description : string;
    body : string;
    tagList : string list [@default []] }
[@@deriving of_yojson]
type new_article_request = { article : new_article } [@@deriving of_yojson]

type tag_list_update =
  | Tags_absent
  | Tags_present of string list

let tag_list_update_of_yojson = function
  | `List values ->
      let rec strings accumulated = function
        | [] -> Ok (Tags_present (List.rev accumulated))
        | `String value :: rest -> strings (value :: accumulated) rest
        | _ -> Error "tagList must contain only strings"
      in
      strings [] values
  | `Null -> Error "tagList must be an array"
  | _ -> Error "tagList must be an array"

type update_article =
  { title : string option [@default None];
    description : string option [@default None];
    body : string option [@default None];
    tagList : tag_list_update [@default Tags_absent] }
[@@deriving of_yojson]
type update_article_request = { article : update_article } [@@deriving of_yojson]

type new_comment = { body : string } [@@deriving of_yojson]
type new_comment_request = { comment : new_comment } [@@deriving of_yojson]

let profile_json (profile : Realworld.profile) =
  `Assoc
    [ ("username", `String profile.username);
      ("bio", Option.fold ~none:`Null ~some:(fun value -> `String value) profile.bio);
      ("image", Option.fold ~none:`Null ~some:(fun value -> `String value) profile.image);
      ("following", `Bool profile.following) ]

let user_json (user : Realworld.user) token =
  `Assoc
    [ ("user",
       `Assoc
         [ ("email", `String user.email);
           ("token", `String token);
           ("username", `String user.username);
           ("bio", Option.fold ~none:`Null ~some:(fun value -> `String value) user.bio);
           ("image", Option.fold ~none:`Null ~some:(fun value -> `String value) user.image) ]) ]

let profile_response profile = `Assoc [ ("profile", profile_json profile) ]

let timestamp value = `String (Ptime.to_rfc3339 ~frac_s:6 value)

let article_json (article : Realworld.article) =
  `Assoc
    [ ("slug", `String article.slug);
      ("title", `String article.title);
      ("description", `String article.description);
      ("body", `String article.body);
      ("tagList", `List (List.map (fun tag -> `String tag) article.tag_list));
      ("createdAt", timestamp article.created_at);
      ("updatedAt", timestamp article.updated_at);
      ("favorited", `Bool article.favorited);
      ("favoritesCount", `Intlit (Int64.to_string article.favorites_count));
      ("author", profile_json article.author) ]

let article_response article = `Assoc [ ("article", article_json article) ]

let articles_response articles count =
  let summary_json article =
    match article_json article with
    | `Assoc fields -> `Assoc (List.remove_assoc "body" fields)
    | json -> json
  in
  `Assoc
    [ ("articles", `List (List.map summary_json articles));
      ("articlesCount", `Intlit (Int64.to_string count)) ]

let comment_json (comment : Realworld.comment) =
  `Assoc
    [ ("id", `Intlit (Int64.to_string comment.id));
      ("createdAt", timestamp comment.created_at);
      ("updatedAt", timestamp comment.updated_at);
      ("body", `String comment.body);
      ("author", profile_json comment.author) ]

let comment_response comment = `Assoc [ ("comment", comment_json comment) ]
let comments_response comments = `Assoc [ ("comments", `List (List.map comment_json comments)) ]
let tags_response tags = `Assoc [ ("tags", `List (List.map (fun tag -> `String tag) tags)) ]

let new_article_command (request : new_article) : Realworld.new_article =
  { title = request.title; description = request.description; body = request.body;
    tag_list = request.tagList }

let article_update_command (request : update_article) : Realworld.article_update =
  { title = request.title; description = request.description; body = request.body;
    tag_list =
      (match request.tagList with
      | Tags_absent -> None
      | Tags_present tags -> Some tags) }
