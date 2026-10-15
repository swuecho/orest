let subject user_id = User_id.to_int64 user_id |> Int64.to_string
let user_id subject = Int64.of_string_opt subject |> Option.map User_id.of_int64

let create ~now ~secret ~lifetime =
  {
    Token_service.issue =
      (fun id -> Jwt_hs256.issue ~now ~lifetime ~secret (subject id));
    verify = (fun token -> Option.bind (Jwt_hs256.verify ~now ~secret token) user_id);
  }
