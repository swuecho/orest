type registration = { email : string; username : string; password : string }
type credentials = { email : string; password : string }
type new_article = New_article of Realworld.new_article
type article_update = Article_update of Realworld.article_update
type comment = Comment of string

type user_update =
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

let user_update ~email:raw_email ~username:raw_username ~password:raw_password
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

let tags values =
  let validated =
    List.mapi
      (fun index value ->
        Validation.string ~field:(Printf.sprintf "tagList[%d]" index)
          [ nonempty, "can't be blank" ] value)
      values
  in
  Validation.map (List.sort_uniq String.compare) (Validation.all validated)

let new_article ~title ~description ~body ~tag_list =
  Validation.map (fun article -> New_article article) @@ Validation.map2
    (fun (title, description, body) tag_list ->
      ({ title; description; body; tag_list } : Realworld.new_article))
    (Validation.map3
       (fun title description body -> title, description, body)
       (Validation.string ~field:"title" [ nonempty, "can't be blank" ] title)
       (Validation.string ~field:"description" [ nonempty, "can't be blank" ] description)
       (Validation.string ~field:"body" [ nonempty, "can't be blank" ] body))
    (tags tag_list)

let article_update ~title ~description ~body ~tag_list =
  if Option.is_none title && Option.is_none description && Option.is_none body
     && Option.is_none tag_list
  then Validation.invalid "article" "must contain at least one field"
  else
    Validation.map (fun update -> Article_update update) @@ Validation.map2
      (fun (title, description, body) tag_list ->
        ({ title; description; body; tag_list } : Realworld.article_update))
      (Validation.map3
         (fun title description body -> title, description, body)
         (Validation.optional
            (Validation.string ~field:"title" [ nonempty, "can't be blank" ]) title)
         (Validation.optional
            (Validation.string ~field:"description" [ nonempty, "can't be blank" ]) description)
         (Validation.optional
            (Validation.string ~field:"body" [ nonempty, "can't be blank" ]) body))
      (match tag_list with
       | None -> Ok None
       | Some values -> Validation.map Option.some (tags values))

let comment_body value =
  Validation.map (fun body -> Comment body)
    (Validation.string ~field:"body" [ nonempty, "can't be blank" ] value)

let pagination ~limit ~offset =
  let integer ~field ~default ~minimum ~maximum = function
    | None -> Ok default
    | Some raw ->
        (match Int32.of_string_opt raw with
         | Some value
           when Int32.compare value minimum >= 0
                && Int32.compare value maximum <= 0 -> Ok value
         | _ -> Validation.invalid field "is invalid")
  in
  Validation.map2 (fun limit offset -> limit, offset)
    (integer ~field:"limit" ~default:20l ~minimum:1l ~maximum:100l limit)
    (integer ~field:"offset" ~default:0l ~minimum:0l ~maximum:Int32.max_int offset)
