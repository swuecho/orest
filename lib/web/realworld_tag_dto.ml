let response tags =
  `Assoc [ ("tags", `List (List.map (fun tag -> `String tag) tags)) ]
