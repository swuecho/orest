let create request =
  Realworld_handler.decode_and_validate_body
    Realworld_article_dto.create_request_of_yojson
    (fun body ->
      let article = body.Realworld_article_dto.article in
      Realworld_article_validation.create ~title:article.title
        ~description:article.description ~body:article.body
        ~tag_list:article.tagList)
    request
