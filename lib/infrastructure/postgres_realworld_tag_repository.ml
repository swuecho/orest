let create pool : Realworld_tag_port.t =
  let list () =
    Postgres_realworld_support.use pool (fun db -> Queries.ListTags.execute db ())
    |> Lwt.map
         (Result.map (List.map (fun (row : Queries.ListTags.row) -> row.tag)))
  in
  { list }
