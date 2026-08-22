type create = { body : string } [@@deriving of_yojson]
type create_request = { comment : create } [@@deriving of_yojson]

let timestamp value = `String (Ptime.to_rfc3339 ~frac_s:6 value)

let json (comment : Realworld.comment) =
  `Assoc
    [ ("id", `Intlit (Comment_id.to_int64 comment.id |> Int64.to_string));
      ("createdAt", timestamp comment.created_at);
      ("updatedAt", timestamp comment.updated_at);
      ("body", `String comment.body);
      ("author", Realworld_profile_dto.json comment.author) ]

let response comment = `Assoc [ ("comment", json comment) ]
let list_response comments = `Assoc [ ("comments", `List (List.map json comments)) ]
