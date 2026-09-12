type t = Owner | Admin | Member | Viewer

let all = [ Owner; Admin; Member; Viewer ]

let to_string = function
  | Owner -> "owner"
  | Admin -> "admin"
  | Member -> "member"
  | Viewer -> "viewer"

let of_string value =
  match String.lowercase_ascii (String.trim value) with
  | "owner" -> Ok Owner
  | "admin" -> Ok Admin
  | "member" -> Ok Member
  | "viewer" -> Ok Viewer
  | other ->
      Error (Printf.sprintf "must be owner, admin, member, or viewer (got %S)" other)

let rank = function Owner -> 3 | Admin -> 2 | Member -> 1 | Viewer -> 0
let max left right = if rank left >= rank right then left else right
let equal left right = left = right
let compare left right = Int.compare (rank left) (rank right)
