type t = Active | Archived

let all = [ Active; Archived ]
let to_string = function Active -> "active" | Archived -> "archived"

let of_string value =
  match String.lowercase_ascii (String.trim value) with
  | "active" -> Ok Active
  | "archived" -> Ok Archived
  | other -> Error (Printf.sprintf "must be active or archived (got %S)" other)

let default = Active
let equal left right = left = right
let to_yojson value = `String (to_string value)

let of_yojson = function
  | `String value -> of_string value
  | _ -> Error "expected a string"

let t_openapi_schema =
  `Assoc
    [
      ("type", `String "string");
      ("enum", `List (List.map (fun value -> `String (to_string value)) all));
    ]
