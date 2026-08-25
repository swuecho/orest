let string = `Assoc [ ("type", `String "string") ]
let integer = `Assoc [ ("type", `String "integer"); ("format", `String "int64") ]
let boolean = `Assoc [ ("type", `String "boolean") ]
let nullable_string = `Assoc [ ("type", `List [ `String "string"; `String "null" ]) ]
let timestamp = `Assoc [ ("type", `String "string"); ("format", `String "date-time") ]
let array items = `Assoc [ ("type", `String "array"); ("items", items) ]

let object_ ?(required = []) properties =
  `Assoc
    [ ("type", `String "object");
      ("properties", `Assoc properties);
      ("required", `List (List.map (fun name -> `String name) required)) ]

let envelope name schema = object_ ~required:[ name ] [ (name, schema) ]

let error =
  let messages = array string in
  envelope "errors"
    (`Assoc
      [ ("type", `String "object");
        ("additionalProperties", messages) ])

let profile =
  object_ ~required:[ "username"; "bio"; "image"; "following" ]
    [ ("username", string); ("bio", nullable_string); ("image", nullable_string);
      ("following", boolean) ]

let profile_response = envelope "profile" profile

let user =
  object_ ~required:[ "email"; "token"; "username"; "bio"; "image" ]
    [ ("email", string); ("token", string); ("username", string);
      ("bio", nullable_string); ("image", nullable_string) ]

let user_response = envelope "user" user

let login_request =
  envelope "user"
    (object_ ~required:[ "email"; "password" ]
       [ ("email", string); ("password", string) ])

let registration_request =
  envelope "user"
    (object_ ~required:[ "username"; "email"; "password" ]
       [ ("username", string); ("email", string); ("password", string) ])

let update_user_request =
  envelope "user"
    (object_
       [ ("email", string); ("username", string); ("password", string);
         ("bio", nullable_string); ("image", nullable_string) ])

let article =
  object_
    ~required:
      [ "slug"; "title"; "description"; "body"; "tagList"; "createdAt";
        "updatedAt"; "favorited"; "favoritesCount"; "author" ]
    [ ("slug", string); ("title", string); ("description", string);
      ("body", string); ("tagList", array string); ("createdAt", timestamp);
      ("updatedAt", timestamp); ("favorited", boolean);
      ("favoritesCount", integer); ("author", profile) ]

let article_response = envelope "article" article

let article_summary =
  match article with
  | `Assoc fields ->
      (match List.assoc_opt "properties" fields with
       | Some (`Assoc properties) ->
           let required =
             match List.assoc_opt "required" fields with
             | Some (`List names) ->
                 `List (List.filter (fun name -> name <> `String "body") names)
             | value -> Option.value ~default:(`List []) value
           in
           `Assoc
             (("properties", `Assoc (List.remove_assoc "body" properties))
              :: ("required", required)
              :: (fields |> List.remove_assoc "properties"
                         |> List.remove_assoc "required"))
       | _ -> article)
  | _ -> article

let article_list_response =
  object_ ~required:[ "articles"; "articlesCount" ]
    [ ("articles", array article_summary); ("articlesCount", integer) ]

let create_article_request =
  envelope "article"
    (object_ ~required:[ "title"; "description"; "body" ]
       [ ("title", string); ("description", string); ("body", string);
         ("tagList", array string) ])

let update_article_request =
  envelope "article"
    (object_
       [ ("title", string); ("description", string); ("body", string);
         ("tagList", array string) ])

let comment =
  object_ ~required:[ "id"; "createdAt"; "updatedAt"; "body"; "author" ]
    [ ("id", integer); ("createdAt", timestamp); ("updatedAt", timestamp);
      ("body", string); ("author", profile) ]

let comment_response = envelope "comment" comment
let comment_list_response = envelope "comments" (array comment)

let create_comment_request =
  envelope "comment" (object_ ~required:[ "body" ] [ ("body", string) ])

let tag_list_response = envelope "tags" (array string)
