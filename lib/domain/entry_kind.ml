type t = Config | Template | Prompt

let all = [ Config; Template; Prompt ]

let to_string = function
  | Config -> "config"
  | Template -> "template"
  | Prompt -> "prompt"

let of_string value =
  match String.lowercase_ascii (String.trim value) with
  | "config" -> Ok Config
  | "template" -> Ok Template
  | "prompt" -> Ok Prompt
  | other -> Error (Printf.sprintf "must be config, template, or prompt (got %S)" other)

let equal left right = left = right
let compare left right = Stdlib.compare left right

include Wire.String_enum (struct
  type nonrec t = t

  let all = all
  let to_string = to_string
  let of_string = of_string
end)
