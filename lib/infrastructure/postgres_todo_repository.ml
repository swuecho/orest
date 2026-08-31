let decode_todo_row (row : Queries.todo_row) : Todo.t =
  { id = row.id; title = row.title; completed = row.completed; order = row.order }

let create (database : Database.t) : Todo_repository.t =
  let list () =
    Database.execute database Queries.ListTodos.query ()
    |> App_effect.map (List.map decode_todo_row)
  in
  let find id =
    Database.execute database Queries.GetTodo.query { id }
    |> App_effect.map (function [] -> None | row :: _ -> Some (decode_todo_row row))
  in
  let create (todo : Todo.create) =
    let params : Queries.CreateTodo.params =
      { title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    Database.execute database Queries.CreateTodo.query params
    |> App_effect.map decode_todo_row
  in
  let patch id (todo : Todo.patch) =
    let params : Queries.PatchTodo.params =
      { id; title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    Database.execute database Queries.PatchTodo.query params
    |> App_effect.map (function [] -> None | row :: _ -> Some (decode_todo_row row))
  in
  let delete id = Database.execute database Queries.DeleteTodo.query { id } in
  let delete_all () = Database.execute database Queries.DeleteAllTodos.query () in
  { list; find; create; patch; delete; delete_all }
