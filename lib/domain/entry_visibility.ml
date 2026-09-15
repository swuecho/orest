type t = Project | Private

let all = [ Project; Private ]
let to_string = function Project -> "project" | Private -> "private"

let of_string value =
  match String.lowercase_ascii (String.trim value) with
  | "project" -> Ok Project
  | "private" -> Ok Private
  | other -> Error (Printf.sprintf "must be project or private (got %S)" other)

let default = Project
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
