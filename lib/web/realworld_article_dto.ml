type create =
  { title : string;
    description : string;
    body : string;
    tag_list : string list [@key "tagList"] [@default []] }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateArticle"]

type create_request = { article : create }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateArticleRequest"]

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

let tag_list_update_openapi_schema =
  Openapi_schema_runtime.array (`Assoc [ ("type", `String "string") ])

type update =
  { title : string option [@default None];
    description : string option [@default None];
    body : string option [@default None];
    tag_list : tag_list_update [@key "tagList"] [@default Tags_absent] }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateArticle"]

type update_request = { article : update }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateArticleRequest"]

let validate_create (request : create_request) =
  let article = request.article in
  Realworld_article_validation.create ~title:article.title
    ~description:article.description ~body:article.body
    ~tag_list:article.tag_list

let validate_update (request : update_request) =
  let article = request.article in
  let tag_list =
    match article.tag_list with
    | Tags_absent -> None
    | Tags_present tags -> Some tags
  in
  Realworld_article_validation.update ~title:article.title
    ~description:article.description ~body:article.body ~tag_list

type article =
  { slug : string;
    title : string;
    description : string;
    body : string;
    tag_list : string list [@key "tagList"];
    created_at : string [@key "createdAt"] [@openapi.format "date-time"];
    updated_at : string [@key "updatedAt"] [@openapi.format "date-time"];
    favorited : bool;
    favorites_count : int64 [@key "favoritesCount"] [@openapi.format "int64"];
    author : Realworld_profile_dto.profile }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "Article"]

type response = { article : article }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "ArticleResponse"]

type article_summary =
  { slug : string;
    title : string;
    description : string;
    tag_list : string list [@key "tagList"];
    created_at : string [@key "createdAt"] [@openapi.format "date-time"];
    updated_at : string [@key "updatedAt"] [@openapi.format "date-time"];
    favorited : bool;
    favorites_count : int64 [@key "favoritesCount"] [@openapi.format "int64"];
    author : Realworld_profile_dto.profile }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "ArticleSummary"]

type list_response =
  { articles : article_summary list;
    articles_count : int64 [@key "articlesCount"] }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "ArticleListResponse"]

let timestamp value = Ptime.to_rfc3339 ~frac_s:6 value

let of_domain (article : Realworld.article) : article =
  { slug = Slug.to_string article.slug;
    title = article.title;
    description = article.description;
    body = article.body;
    tag_list = article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = article.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_domain article.author }

let summary_of_domain (article : Realworld.article) : article_summary =
  { slug = Slug.to_string article.slug;
    title = article.title;
    description = article.description;
    tag_list = article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = article.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_domain article.author }

let response article = response_to_yojson { article = of_domain article }

let list_response articles count =
  list_response_to_yojson
    { articles = List.map summary_of_domain articles; articles_count = count }
