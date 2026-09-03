type response = { title : string; completed : bool; order : int32; url : string }
[@@deriving to_yojson, openapi_schema]

type create_request = {
  title : string;
  completed : bool; [@default false]
  order : int32; [@default 0l]
}
[@@deriving of_yojson { strict = true }, openapi_schema]

type patch_request = {
  title : string option; [@default None]
  completed : bool option; [@default None]
  order : int32 option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema]

let validate_title =
  Validation.string ~field:"title"
    [ (Validation.nonempty, "can't be blank") ]

let validate_create (request : create_request) =
  let open Result.Syntax in
  let+ title = validate_title request.title in
  ({
     title;
     completed = request.completed;
     order = request.order;
   }
    : Todo.create)

let validate_patch (request : patch_request) =
  let open Result.Syntax in
  let+ title = Validation.optional validate_title request.title in
  ({
     title;
     completed = request.completed;
     order = request.order;
   }
    : Todo.patch)

let response_json ~public_todos_url (todo : Todo.t) =
  response_to_yojson
    {
      title = todo.title;
      completed = todo.completed;
      order = todo.order;
      url = Printf.sprintf "%s/%Ld" public_todos_url todo.id;
    }
