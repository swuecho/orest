type create = private Create of Realworld.new_article
type update = private Update of Realworld.article_update

val create : Realworld.new_article -> create
val update : Realworld.article_update -> update
