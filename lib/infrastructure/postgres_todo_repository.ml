let todo_of_row (row : Queries.todo_row) : Todo.t =
  { id = row.id; title = row.title; completed = row.completed; order = row.order }

let create (database : Database.t) : Todo_repository.t =
  let list () =
    Database.execute database Queries.ListTodos.query ()
    |> Lwt.map (Result.map (List.map todo_of_row))
  in
  let find id =
    Database.execute database Queries.GetTodo.query { id }
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let create (todo : Todo.create) =
    let params : Queries.CreateTodo.params =
      { title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    Database.execute database Queries.CreateTodo.query params
    |> Lwt.map (Result.map todo_of_row)
  in
  let patch id (todo : Todo.patch) =
    let params : Queries.PatchTodo.params =
      { id; title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    Database.execute database Queries.PatchTodo.query params
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let delete id = Database.execute database Queries.DeleteTodo.query { id } in
  let delete_all () = Database.execute database Queries.DeleteAllTodos.query () in
  { list; find; create; patch; delete; delete_all }
