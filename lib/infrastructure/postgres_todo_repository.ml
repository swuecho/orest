module Runtime = Sqlc_ocaml_runtime_lwt

let todo_of_row (row : Queries.todo_row) : Todo.t =
  { id = row.id; title = row.title; completed = row.completed; order = row.order }

let map_database_error result =
  Result.map_error
    (fun error -> App_error.Repository_failure (Caqti_error.show error))
    result

let create pool : Todo_repository.t =
  let use operation = Runtime.Database.use pool operation in
  let list () =
    use (fun db -> Queries.ListTodos.execute db ())
    |> Lwt.map map_database_error
    |> Lwt.map (Result.map (List.map todo_of_row))
  in
  let find id =
    use (fun db -> Queries.GetTodo.execute db { id })
    |> Lwt.map map_database_error
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let create (todo : Todo.create) =
    let params : Queries.CreateTodo.params =
      { title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    use (fun db -> Queries.CreateTodo.execute db params)
    |> Lwt.map map_database_error
    |> Lwt.map (Result.map todo_of_row)
  in
  let patch id (todo : Todo.patch) =
    let params : Queries.PatchTodo.params =
      { id; title = todo.title; completed = todo.completed; todo_order = todo.order }
    in
    use (fun db -> Queries.PatchTodo.execute db params)
    |> Lwt.map map_database_error
    |> Lwt.map (Result.map (function [] -> None | row :: _ -> Some (todo_of_row row)))
  in
  let delete id =
    use (fun db -> Queries.DeleteTodo.execute db { id })
    |> Lwt.map map_database_error
  in
  let delete_all () =
    use (fun db -> Queries.DeleteAllTodos.execute db ())
    |> Lwt.map map_database_error
  in
  { list; find; create; patch; delete; delete_all }
