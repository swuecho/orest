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

let create_command (request : create_request) : Todo.create =
  { title = request.title; completed = request.completed; order = request.order }

let patch_command (request : patch_request) : Todo.patch =
  { title = request.title; completed = request.completed; order = request.order }

let response_json ~public_todos_url (todo : Todo.t) =
  response_to_yojson
    { title = todo.title;
      completed = todo.completed;
      order = todo.order;
      url = Printf.sprintf "%s/%Ld" public_todos_url todo.id }
