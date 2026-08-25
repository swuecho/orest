let create =
  Endpoint.validated_json_body
    ~schema:Realworld_schema.create_article_request
    ~validate:(fun (body : Realworld_article_dto.create_request) ->
      let article = body.Realworld_article_dto.article in
      Realworld_article_validation.create ~title:article.title
        ~description:article.description ~body:article.body
        ~tag_list:article.tagList)
    Realworld_article_dto.create_request_of_yojson

let update =
  Endpoint.validated_json_body
    ~schema:Realworld_schema.update_article_request
    ~validate:(fun (body : Realworld_article_dto.update_request) ->
      let article = body.Realworld_article_dto.article in
      let tag_list =
        match article.tagList with
        | Realworld_article_dto.Tags_absent -> None
        | Realworld_article_dto.Tags_present tags -> Some tags
      in
      Realworld_article_validation.update ~title:article.title
        ~description:article.description ~body:article.body ~tag_list)
    Realworld_article_dto.update_request_of_yojson
