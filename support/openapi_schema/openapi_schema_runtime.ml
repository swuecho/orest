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

(* A payload variant is encoded by [ppx_deriving_yojson] as a JSON array whose first
   element is the constructor name and whose remaining elements are the arguments, so
   one branch of the union is an array with a [const] tag. [args] are the schemas of
   the constructor's arguments, empty for a nullary constructor. *)
let tagged tag args =
  `Assoc
    [
      ("type", `String "array");
      ("prefixItems", `List (`Assoc [ ("const", `String tag) ] :: args));
      ("minItems", `Int (1 + List.length args));
      ("maxItems", `Int (1 + List.length args));
    ]

(* The union of a payload variant's tagged branches. [component] records the name that
   turns the whole schema into an OpenAPI component. *)
let one_of ?component schemas =
  let component_field =
    match component with
    | None -> []
    | Some name -> [ ("x-component-name", `String name) ]
  in
  `Assoc (("oneOf", `List schemas) :: component_field)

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
