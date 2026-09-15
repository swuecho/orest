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

(* Wire codec: a string with the closed set of kinds as its enum. *)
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
