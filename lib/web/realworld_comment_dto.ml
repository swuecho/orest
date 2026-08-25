type create = { body : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateComment"]

type create_request = { comment : create }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateCommentRequest"]

let validate_create (request : create_request) =
  Validation.map Realworld_comment_command.create
    (Validation.string ~field:"body"
       [ (Validation.nonempty, "can't be blank") ]
       request.comment.body)

type comment = {
  id : int64; [@openapi.format "int64"]
  created_at : string; [@key "createdAt"] [@openapi.format "date-time"]
  updated_at : string; [@key "updatedAt"] [@openapi.format "date-time"]
  body : string;
  author : Realworld_profile_dto.profile;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Comment"]

type response = { comment : comment }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "CommentResponse"]

type list_response = { comments : comment list }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "CommentListResponse"]

let timestamp value = Ptime.to_rfc3339 ~frac_s:6 value

let of_domain (comment : Realworld.comment) =
  {
    id = Comment_id.to_int64 comment.id;
    created_at = timestamp comment.created_at;
    updated_at = timestamp comment.updated_at;
    body = comment.body;
    author = Realworld_profile_dto.of_domain comment.author;
  }

let response comment = response_to_yojson { comment = of_domain comment }

let list_response comments =
  list_response_to_yojson { comments = List.map of_domain comments }
