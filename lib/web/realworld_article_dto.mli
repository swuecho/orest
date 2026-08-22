type create = private
  { title : string;
    description : string;
    body : string;
    tagList : string list }
type create_request = private { article : create }
type tag_list_update = private Tags_absent | Tags_present of string list
type update = private
  { title : string option;
    description : string option;
    body : string option;
    tagList : tag_list_update }
type update_request = private { article : update }

val create_request_of_yojson : Yojson.Safe.t -> (create_request, string) result
val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val json : Realworld.article -> Yojson.Safe.t
val response : Realworld.article -> Yojson.Safe.t
val list_response : Realworld.article list -> int64 -> Yojson.Safe.t
