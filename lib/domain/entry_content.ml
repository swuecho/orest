type t = { text : string; hash : string }

let maximum_length = 1_048_576

let of_string text =
  let hash = Digestif.SHA256.(to_hex (digest_string text)) in
  { text; hash }

let parse text =
  if String.trim text = "" then Error "can't be blank"
  else if String.length text > maximum_length then Error "is too large"
  else Ok (of_string text)

let to_string content = content.text
let hash content = content.hash
let equal left right = String.equal left.text right.text
