let create =
  Endpoint.validated_json_body
    ~schema:Realworld_schema.create_article_request
    ~validate:(fun body ->
      let article = body.Realworld_article_dto.article in
      Realworld_article_validation.create ~title:article.title
        ~description:article.description ~body:article.body
        ~tag_list:article.tagList)
    Realworld_article_dto.create_request_of_yojson
