type login_user = { email : string; password : string } [@@deriving of_yojson]
type login_request = { user : login_user } [@@deriving of_yojson]

type new_user = { username : string; email : string; password : string }
[@@deriving of_yojson]
type registration_request = { user : new_user } [@@deriving of_yojson]

type nullable_string = Absent | Present of string option

let nullable_string_of_yojson = function
  | `Null -> Ok (Present None)
  | `String "" -> Ok (Present None)
  | `String value -> Ok (Present (Some value))
  | _ -> Error "expected a string or null"

type update =
  { email : string option [@default None];
    username : string option [@default None];
    password : string option [@default None];
    bio : nullable_string [@default Absent];
    image : nullable_string [@default Absent] }
[@@deriving of_yojson]
type update_request = { user : update } [@@deriving of_yojson]

let to_validated_update body =
  let update = body.user in
  let nullable = function
    | Absent -> None
    | Present value -> Some value
  in
  Realworld_user_validation.update ~email:update.email
    ~username:update.username ~password:update.password
    ~bio:(nullable update.bio) ~image:(nullable update.image)

let response (user : Realworld.user) token =
  `Assoc
    [ ("user",
       `Assoc
         [ ("email", `String (Email.to_string user.email));
           ("token", `String token);
           ("username", `String (Username.to_string user.username));
           ("bio", Option.fold ~none:`Null ~some:(fun value -> `String value) user.bio);
           ("image", Option.fold ~none:`Null ~some:(fun value -> `String value) user.image) ]) ]

let response_with_token (user, token) = response user token
