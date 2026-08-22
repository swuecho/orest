type registration = { email : string; username : string; password : string }
type credentials = { email : string; password : string }

type update =
  { email : string option;
    username : string option;
    password : string option;
    bio : string option option;
    image : string option option }

let nonempty value = value <> ""
let minimum length value = String.length value >= length

let email value =
  Validation.string ~field:"email"
    [ nonempty, "can't be blank";
      (fun candidate ->
        match String.index_opt candidate '@' with
        | Some index -> index > 0 && index < String.length candidate - 1
        | None -> false),
      "is invalid" ]
    value

let username value =
  Validation.string ~field:"username" [ nonempty, "can't be blank" ] value

let password value =
  Validation.string ~trim:false ~field:"password"
    [ nonempty, "can't be blank";
      minimum 8, "is too short (minimum is 8 characters)" ]
    value

let login_password value =
  Validation.string ~trim:false ~field:"password"
    [ nonempty, "can't be blank" ] value

let registration ~email:raw_email ~username:raw_username ~password:raw_password =
  Validation.map3
    (fun email username password -> { email; username; password })
    (email raw_email) (username raw_username) (password raw_password)

let credentials ~email:raw_email ~password:raw_password =
  Validation.map2
    (fun email password -> { email; password })
    (email raw_email) (login_password raw_password)

let update ~email:raw_email ~username:raw_username ~password:raw_password
    ~bio ~image =
  if Option.is_none raw_email && Option.is_none raw_username
     && Option.is_none raw_password && Option.is_none bio && Option.is_none image
  then Validation.invalid "user" "must contain at least one field"
  else
    Validation.map3
      (fun email username password -> { email; username; password; bio; image })
      (Validation.optional email raw_email)
      (Validation.optional username raw_username)
      (Validation.optional password raw_password)
