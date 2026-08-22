type todo_response =
  { title : string;
    completed : bool;
    order : int32;
    url : string }
[@@deriving to_yojson]

type create_body =
  { title : string;
    completed : bool [@default false];
    order : int32 [@default 0l] }
[@@deriving of_yojson]

type patch_body =
  { title : string option [@default None];
    completed : bool option [@default None];
    order : int32 option [@default None] }
[@@deriving of_yojson]

let todo_row_json ~public_todos_url (row : Queries.todo_row) =
  todo_response_to_yojson
    { title = row.title;
      completed = row.completed;
      order = row.order;
      url = Printf.sprintf "%s/%Ld" public_todos_url row.id }
