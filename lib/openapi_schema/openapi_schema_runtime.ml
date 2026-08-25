let array items =
  `Assoc [ ("type", `String "array"); ("items", items) ]

let nullable schema =
  `Assoc
    [ ("anyOf", `List [ schema; `Assoc [ ("type", `String "null") ] ]) ]

let rec with_format format = function
  | `Assoc fields ->
      (match List.assoc_opt "anyOf" fields with
       | Some (`List (value :: rest)) ->
           `Assoc
             (("anyOf", `List (with_format format value :: rest))
              :: List.remove_assoc "anyOf" fields)
       | _ -> `Assoc (("format", `String format) :: fields))
  | schema -> schema

let record ?component ~required properties =
  `Assoc
    ([ ("type", `String "object");
       ("properties", `Assoc properties);
       ("required", `List (List.map (fun name -> `String name) required));
       ("additionalProperties", `Bool false) ]
     @ match component with
       | None -> []
       | Some name -> [ ("x-component-name", `String name) ])
