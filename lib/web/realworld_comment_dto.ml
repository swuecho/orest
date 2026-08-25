type create = { body : string }
[@@deriving of_yojson, openapi_schema]

type create_request = { comment : create }
[@@deriving of_yojson, openapi_schema]

let validate_create (request : create_request) =
  Realworld_comment_validation.create request.comment.body

type comment =
  { id : int64 [@openapi.format "int64"];
    createdAt : string [@openapi.format "date-time"];
    updatedAt : string [@openapi.format "date-time"];
    body : string;
    author : Realworld_profile_dto.profile }
[@@deriving to_yojson, openapi_schema]

type response = { comment : comment }
[@@deriving to_yojson, openapi_schema]

type list_response = { comments : comment list }
[@@deriving to_yojson, openapi_schema]

let timestamp value = Ptime.to_rfc3339 ~frac_s:6 value

let of_domain (comment : Realworld.comment) =
  { id = Comment_id.to_int64 comment.id;
    createdAt = timestamp comment.created_at;
    updatedAt = timestamp comment.updated_at;
    body = comment.body;
    author = Realworld_profile_dto.of_domain comment.author }

let response comment = response_to_yojson { comment = of_domain comment }

let list_response comments =
  list_response_to_yojson { comments = List.map of_domain comments }
