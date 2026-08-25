type response =
  { title : string;
    completed : bool;
    order : int32;
    url : string }
[@@deriving to_yojson, openapi_schema]

type create_request =
  { title : string;
    completed : bool [@default false];
    order : int32 [@default 0l] }
[@@deriving of_yojson, openapi_schema]

type patch_request =
  { title : string option [@default None];
    completed : bool option [@default None];
    order : int32 option [@default None] }
[@@deriving of_yojson, openapi_schema]

let title value =
  Validation.string ~field:"title"
    [ (fun title -> title <> ""), "can't be blank" ] value

let validate_create (request : create_request) =
  Validation.map
    (fun title : Todo.create ->
      { title; completed = request.completed; order = request.order })
    (title request.title)

let validate_patch (request : patch_request) =
  Validation.map
    (fun title : Todo.patch ->
      { title; completed = request.completed; order = request.order })
    (Validation.optional title request.title)

let response_json ~public_todos_url (todo : Todo.t) =
  response_to_yojson
    { title = todo.title;
      completed = todo.completed;
      order = todo.order;
      url = Printf.sprintf "%s/%Ld" public_todos_url todo.id }
