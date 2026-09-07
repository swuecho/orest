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
  created_at : Timestamp.t; [@key "createdAt"]
  updated_at : Timestamp.t; [@key "updatedAt"]
  body : string;
  author : Realworld_profile_dto.profile;
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Comment"]

let of_view (view : Realworld_comment_view.t) =
  let comment = view.comment in
  {
    id = Comment_id.to_int64 comment.id;
    created_at = comment.created_at;
    updated_at = comment.updated_at;
    body = Comment_body.to_string comment.body;
    author = Realworld_profile_dto.of_view view.author;
  }

let comment_codec =
  Api_codec.Response.make ~schema:comment_openapi_schema ~encode:comment_to_yojson
  |> Api_codec.Response.contramap of_view

let response_codec =
  Api_codec.Response.wrap ~key:"comment" ~component:"CommentResponse" comment_codec

let list_response_codec =
  Api_codec.Response.(
    wrap ~key:"comments" ~component:"CommentListResponse" (list comment_codec))

let response = Api_codec.Response.encode response_codec
let list_response = Api_codec.Response.encode list_response_codec
let response_openapi_schema = Api_codec.Response.schema response_codec
let list_response_openapi_schema = Api_codec.Response.schema list_response_codec
