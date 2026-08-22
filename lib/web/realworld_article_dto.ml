type create =
  { title : string;
    description : string;
    body : string;
    tagList : string list [@default []] }
[@@deriving of_yojson]
type create_request = { article : create } [@@deriving of_yojson]

type tag_list_update = Tags_absent | Tags_present of string list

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

type update =
  { title : string option [@default None];
    description : string option [@default None];
    body : string option [@default None];
    tagList : tag_list_update [@default Tags_absent] }
[@@deriving of_yojson]
type update_request = { article : update } [@@deriving of_yojson]

let timestamp value = `String (Ptime.to_rfc3339 ~frac_s:6 value)

let json (article : Realworld.article) =
  `Assoc
    [ ("slug", `String (Slug.to_string article.slug));
      ("title", `String article.title);
      ("description", `String article.description);
      ("body", `String article.body);
      ("tagList", `List (List.map (fun tag -> `String tag) article.tag_list));
      ("createdAt", timestamp article.created_at);
      ("updatedAt", timestamp article.updated_at);
      ("favorited", `Bool article.favorited);
      ("favoritesCount", `Intlit (Int64.to_string article.favorites_count));
      ("author", Realworld_profile_dto.json article.author) ]

let response article = `Assoc [ ("article", json article) ]

let list_response articles count =
  let summary_json article =
    match json article with
    | `Assoc fields -> `Assoc (List.remove_assoc "body" fields)
    | json -> json
  in
  `Assoc
    [ ("articles", `List (List.map summary_json articles));
      ("articlesCount", `Intlit (Int64.to_string count)) ]
