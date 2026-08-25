type response = { title : string; completed : bool; order : int32; url : string }
[@@deriving to_yojson, openapi_schema]

let non_blank value =
  if String.trim value = "" then
    Error (Validate.BaseError { code = "blank"; params = [] })
  else Ok ()

type create_request = {
  title : string; [@custom non_blank]
  completed : bool; [@default false]
  order : int32; [@default 0l]
}
[@@deriving of_yojson { strict = true }, openapi_schema, validate]

type patch_request = {
  title : (string[@custom non_blank]) option; [@default None]
  completed : bool option; [@default None]
  order : int32 option; [@default None]
}
[@@deriving of_yojson { strict = true }, openapi_schema, validate]

let validate_create (request : create_request) =
  validate_create_request request
  |> Validate_adapter.result
  |> Result.map (fun (request : create_request) ->
      ({
         title = String.trim request.title;
         completed = request.completed;
         order = request.order;
       }
        : Todo.create))

let validate_patch (request : patch_request) =
  validate_patch_request request
  |> Validate_adapter.result
  |> Result.map (fun (request : patch_request) ->
      ({
         title = Option.map String.trim request.title;
         completed = request.completed;
         order = request.order;
       }
        : Todo.patch))

let response_json ~public_todos_url (todo : Todo.t) =
  response_to_yojson
    {
      title = todo.title;
      completed = todo.completed;
      order = todo.order;
      url = Printf.sprintf "%s/%Ld" public_todos_url todo.id;
    }
