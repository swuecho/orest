type create = Create of Realworld.new_article
type update = Update of Realworld.article_update

let create article = Create article
let update article = Update article
