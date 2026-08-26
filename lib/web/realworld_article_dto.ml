type create = {
  title : string;
  description : string;
  body : string;
  tag_list : string list; [@key "tagList"] [@default []]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateArticle"]

type create_request = { article : create }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateArticleRequest"]

type tag_list_update = Tags_absent | Tags_present of string list

(* This adapter is intentionally custom: [@default] identifies a missing field,
   while an explicit null must remain a decoding error. A derived [option]
   decoder would collapse those two wire states. *)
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

let tag_list_update_openapi_schema =
  Openapi_schema_runtime.array (`Assoc [ ("type", `String "string") ])

type update = {
  title : string option; [@default None]
  description : string option; [@default None]
  body : string option; [@default None]
  tag_list : tag_list_update; [@key "tagList"] [@default Tags_absent]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateArticle"]

type update_request = { article : update }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateArticleRequest"]

let validate_create (request : create_request) =
  let article = request.article in
  let field name parse value = Validation.parsed ~field:name parse value in
  let tags values =
    values
    |> List.mapi (fun index value ->
        Validation.parsed
          ~field:(Printf.sprintf "tagList[%d]" index)
          Article_tag.parse value)
    |> Validation.all
    |> Validation.map (List.sort_uniq Article_tag.compare)
  in
  Validation.map2
    (fun (title, description, body) tag_list ->
      ({ title; description; body; tag_list } : Realworld.new_article))
    (Validation.map3
       (fun title description body -> (title, description, body))
       (field "title" Article_title.parse article.title)
       (field "description" Article_description.parse article.description)
       (field "body" Article_body.parse article.body))
    (tags article.tag_list)

let validate_update (request : update_request) =
  let article = request.article in
  let tag_list =
    match article.tag_list with Tags_absent -> None | Tags_present tags -> Some tags
  in
  if
    Option.is_none article.title
    && Option.is_none article.description
    && Option.is_none article.body && Option.is_none tag_list
  then Validation.invalid "article" "must contain at least one field"
  else
    let field name parse value = Validation.parsed ~field:name parse value in
    let tags values =
      values
      |> List.mapi (fun index value ->
          Validation.parsed
            ~field:(Printf.sprintf "tagList[%d]" index)
            Article_tag.parse value)
      |> Validation.all
      |> Validation.map (List.sort_uniq Article_tag.compare)
    in
    Validation.map2
      (fun (title, description, body) tag_list ->
        ({ title; description; body; tag_list } : Realworld.article_update))
      (Validation.map3
         (fun title description body -> (title, description, body))
         (Validation.optional (field "title" Article_title.parse) article.title)
         (Validation.optional
            (field "description" Article_description.parse)
            article.description)
         (Validation.optional (field "body" Article_body.parse) article.body))
      (Validation.optional tags tag_list)

let validate_pagination ~limit ~offset =
  let integer ~field ~default ~minimum ~maximum = function
    | None -> Ok default
    | Some raw -> (
        match Int32.of_string_opt raw with
        | Some value
          when Int32.compare value minimum >= 0 && Int32.compare value maximum <= 0 ->
            Ok value
        | _ -> Validation.invalid field "is invalid")
  in
  Validation.map2
    (fun limit offset -> (limit, offset))
    (integer ~field:"limit" ~default:20l ~minimum:1l ~maximum:100l limit)
    (integer ~field:"offset" ~default:0l ~minimum:0l ~maximum:Int32.max_int offset)

type article = {
  slug : string;
  title : string;
  description : string;
  body : string;
  tag_list : string list; [@key "tagList"]
  created_at : string; [@key "createdAt"] [@openapi.format "date-time"]
  updated_at : string; [@key "updatedAt"] [@openapi.format "date-time"]
  favorited : bool;
  favorites_count : int64; [@key "favoritesCount"] [@openapi.format "int64"]
  author : Realworld_profile_dto.profile;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Article"]

type response = { article : article }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ArticleResponse"]

type article_summary = {
  slug : string;
  title : string;
  description : string;
  tag_list : string list; [@key "tagList"]
  created_at : string; [@key "createdAt"] [@openapi.format "date-time"]
  updated_at : string; [@key "updatedAt"] [@openapi.format "date-time"]
  favorited : bool;
  favorites_count : int64; [@key "favoritesCount"] [@openapi.format "int64"]
  author : Realworld_profile_dto.profile;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ArticleSummary"]

type list_response = {
  articles : article_summary list;
  articles_count : int64; [@key "articlesCount"]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "ArticleListResponse"]

let timestamp value = Ptime.to_rfc3339 ~frac_s:6 value

let of_domain (article : Realworld.article) : article =
  {
    slug = Slug.to_string article.slug;
    title = Article_title.to_string article.title;
    description = Article_description.to_string article.description;
    body = Article_body.to_string article.body;
    tag_list = List.map Article_tag.to_string article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = article.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_domain article.author;
  }

let summary_of_domain (article : Realworld.article) : article_summary =
  {
    slug = Slug.to_string article.slug;
    title = Article_title.to_string article.title;
    description = Article_description.to_string article.description;
    tag_list = List.map Article_tag.to_string article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = article.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_domain article.author;
  }

let response article = response_to_yojson { article = of_domain article }

let list_response articles count =
  list_response_to_yojson
    { articles = List.map summary_of_domain articles; articles_count = count }
