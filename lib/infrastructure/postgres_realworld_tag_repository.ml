let create (database : Database.t) : Realworld_tag_port.t =
  let list () =
    Database.execute database Queries.ListTags.query ()
    |> Lwt.map (Result.map (List.map (fun (row : Queries.ListTags.row) -> row.tag)))
  in
  { list }
