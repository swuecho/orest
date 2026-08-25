val create :
  (Realworld_article_dto.create_request,
   Realworld_article_validation.create) Endpoint.json_body

val update :
  (Realworld_article_dto.update_request,
   Realworld_article_validation.update) Endpoint.json_body
