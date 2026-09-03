type create = { body : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateComment"]

type create_request = { comment : create }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "CreateCommentRequest"]

let validate_create (request : create_request) =
  let open Result.Syntax in
  let+ body = Validation.parsed ~field:"body" Comment_body.parse request.comment.body in
  body

let create_codec =
  Api_codec.Request.make ~schema:create_request_openapi_schema
    ~decode:create_request_of_yojson ~validate:validate_create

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

let of_view (view : Realworld_comment_view.t) =
  let comment = view.comment in
  {
    id = Comment_id.to_int64 comment.id;
    created_at = timestamp comment.created_at;
    updated_at = timestamp comment.updated_at;
    body = Comment_body.to_string comment.body;
    author = Realworld_profile_dto.of_view view.author;
  }

let response comment = response_to_yojson { comment = of_view comment }

let list_response comments =
  list_response_to_yojson { comments = List.map of_view comments }

let response_codec =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:response

let list_response_codec =
  Api_codec.Response.make ~schema:list_response_openapi_schema ~encode:list_response
