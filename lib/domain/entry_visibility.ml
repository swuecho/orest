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

include Wire.String_enum (struct
  type nonrec t = t

  let all = all
  let to_string = to_string
  let of_string = of_string
end)
