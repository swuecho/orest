let create (database : Database.t) : Realworld_tag_port.t =
  let list () =
    Database.execute database Queries.ListTags.query ()
    |> Lwt_result.map (List.map (fun (row : Queries.ListTags.row) -> row.tag))
  in
  { list }
