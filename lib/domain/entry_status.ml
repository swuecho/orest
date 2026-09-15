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

include Wire.String_enum (struct
  type nonrec t = t

  let all = all
  let to_string = to_string
  let of_string = of_string
end)
