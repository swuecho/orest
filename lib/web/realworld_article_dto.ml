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

let tags values =
  let open Result.Syntax in
  let+ tags = Validation.parsed_list ~field:"tagList" Article_tag.parse values in
  List.sort_uniq Article_tag.compare tags

let validate_create (request : create_request) =
  let open Result.Syntax in
  let article = request.article in
  let+ title = Validation.parsed ~field:"title" Article_title.parse article.title
  and+ description =
    Validation.parsed ~field:"description" Article_description.parse article.description
  and+ body = Validation.parsed ~field:"body" Article_body.parse article.body
  and+ tag_list = tags article.tag_list in
  ({ title; description; body; tag_list } : Realworld.new_article)

let validate_update (request : update_request) =
  let open Result.Syntax in
  let article = request.article in
  let tag_list =
    match article.tag_list with Tags_absent -> None | Tags_present tags -> Some tags
  in
  let* () =
    Validation.require_any ~field:"article"
      [
        Option.is_some article.title;
        Option.is_some article.description;
        Option.is_some article.body;
        Option.is_some tag_list;
      ]
  in
  let+ title =
    Validation.optional_parsed ~field:"title" Article_title.parse article.title
  and+ description =
    Validation.optional_parsed ~field:"description" Article_description.parse
      article.description
  and+ body = Validation.optional_parsed ~field:"body" Article_body.parse article.body
  and+ tag_list = Validation.optional tags tag_list in
  ({ title; description; body; tag_list } : Realworld.article_update)

let create_codec =
  Api_codec.Request.make ~schema:create_request_openapi_schema
    ~decode:create_request_of_yojson ~validate:validate_create

let update_codec =
  Api_codec.Request.make ~schema:update_request_openapi_schema
    ~decode:update_request_of_yojson ~validate:validate_update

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

let of_view (view : Realworld_article_view.t) : article =
  let article = view.article in
  {
    slug = Slug.to_string article.slug;
    title = Article_title.to_string article.title;
    description = Article_description.to_string article.description;
    body = Article_body.to_string article.body;
    tag_list = List.map Article_tag.to_string article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = view.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_view view.author;
  }

let summary_of_view (view : Realworld_article_view.t) : article_summary =
  let article = view.article in
  {
    slug = Slug.to_string article.slug;
    title = Article_title.to_string article.title;
    description = Article_description.to_string article.description;
    tag_list = List.map Article_tag.to_string article.tag_list;
    created_at = timestamp article.created_at;
    updated_at = timestamp article.updated_at;
    favorited = view.favorited;
    favorites_count = article.favorites_count;
    author = Realworld_profile_dto.of_view view.author;
  }

let response article = response_to_yojson { article = of_view article }

let list_response articles count =
  list_response_to_yojson
    { articles = List.map summary_of_view articles; articles_count = count }

let response_codec =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:response

let list_response_codec =
  Api_codec.Response.make ~schema:list_response_openapi_schema
    ~encode:(fun (articles, count) -> list_response articles count)
