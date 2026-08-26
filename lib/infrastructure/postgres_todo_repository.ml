let todo_of_row (row : Queries.todo_row) : Todo.t =
  { id = row.id; title = row.title; completed = row.completed; order = row.order }

let create (database : Database.t) : Todo_repository.t =
  let use ~operation execute = Database.with_connection ~operation database execute in
  let list () =
    use ~operation:Queries.ListTodos.operation (fun db ->
        Queries.ListTodos.execute db ())
    |> Lwt.map (Result.map (List.map todo_of_row))
  in
  let find id =
    use ~operation:Queries.GetTodo.operation (fun db ->
        Queries.GetTodo.execute db { id })
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let create (todo : Todo.create) =
    let params : Queries.CreateTodo.params =
      { title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    use ~operation:Queries.CreateTodo.operation (fun db ->
        Queries.CreateTodo.execute db params)
    |> Lwt.map (Result.map todo_of_row)
  in
  let patch id (todo : Todo.patch) =
    let params : Queries.PatchTodo.params =
      { id; title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    use ~operation:Queries.PatchTodo.operation (fun db ->
        Queries.PatchTodo.execute db params)
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let delete id =
    use ~operation:Queries.DeleteTodo.operation (fun db ->
        Queries.DeleteTodo.execute db { id })
  in
  let delete_all () =
    use ~operation:Queries.DeleteAllTodos.operation (fun db ->
        Queries.DeleteAllTodos.execute db ())
  in
  { list; find; create; patch; delete; delete_all }
