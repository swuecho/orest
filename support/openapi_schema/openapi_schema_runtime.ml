let array items = `Assoc [ ("type", `String "array"); ("items", items) ]

let nullable schema =
  `Assoc [ ("anyOf", `List [ schema; `Assoc [ ("type", `String "null") ] ]) ]

(* Merge constraint fields into an object schema, overriding any existing field of the
   same name. An [option] schema is [anyOf [schema; null]], so the constraints go on
   the concrete branch rather than beside [anyOf]. *)
let rec constrain fields = function
  | `Assoc existing when List.mem_assoc "anyOf" existing ->
      let anyOf =
        match List.assoc "anyOf" existing with
        | `List (first :: rest) -> `List (constrain fields first :: rest)
        | other -> other
      in
      `Assoc (("anyOf", anyOf) :: List.remove_assoc "anyOf" existing)
  | `Assoc existing ->
      let names = List.map fst fields in
      let kept = List.filter (fun (name, _) -> not (List.mem name names)) existing in
      `Assoc (fields @ kept)
  | schema -> schema

let with_format format schema = constrain [ ("format", `String format) ] schema

let record ?component ~required properties =
  `Assoc
    ([
       ("type", `String "object");
       ("properties", `Assoc properties);
       ("required", `List (List.map (fun name -> `String name) required));
       ("additionalProperties", `Bool false);
     ]
    @
    match component with
    | None -> []
    | Some name -> [ ("x-component-name", `String name) ])
