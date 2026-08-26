let create (database : Database.t) : Realworld_tag_port.t =
  let list () =
    Database.with_connection ~operation:Queries.ListTags.operation database (fun db ->
        Queries.ListTags.execute db ())
    |> Lwt.map (Result.map (List.map (fun (row : Queries.ListTags.row) -> row.tag)))
  in
  { list }
