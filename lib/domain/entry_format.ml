type t = Text | Json | Yaml | Markdown

let all = [ Text; Json; Yaml; Markdown ]

let to_string = function
  | Text -> "text"
  | Json -> "json"
  | Yaml -> "yaml"
  | Markdown -> "markdown"

let of_string value =
  match String.lowercase_ascii (String.trim value) with
  | "text" -> Ok Text
  | "json" -> Ok Json
  | "yaml" -> Ok Yaml
  | "markdown" -> Ok Markdown
  | other ->
      Error (Printf.sprintf "must be text, json, yaml, or markdown (got %S)" other)

let default = Text
let equal left right = left = right

include Wire.String_enum (struct
  type nonrec t = t

  let all = all
  let to_string = to_string
  let of_string = of_string
end)
