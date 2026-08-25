type create = Create of Realworld.new_article
type update = Update of Realworld.article_update

let nonempty value = value <> ""

let tags values =
  let validated =
    List.mapi
      (fun index value ->
        Validation.string
          ~field:(Printf.sprintf "tagList[%d]" index)
          [ (nonempty, "can't be blank") ]
          value)
      values
  in
  Validation.map (List.sort_uniq String.compare) (Validation.all validated)

let create ~title ~description ~body ~tag_list =
  Validation.map (fun article -> Create article)
  @@ Validation.map2
       (fun (title, description, body) tag_list ->
         ({ title; description; body; tag_list } : Realworld.new_article))
       (Validation.map3
          (fun title description body -> (title, description, body))
          (Validation.string ~field:"title" [ (nonempty, "can't be blank") ] title)
          (Validation.string ~field:"description"
             [ (nonempty, "can't be blank") ]
             description)
          (Validation.string ~field:"body" [ (nonempty, "can't be blank") ] body))
       (tags tag_list)

let update ~title ~description ~body ~tag_list =
  if
    Option.is_none title && Option.is_none description && Option.is_none body
    && Option.is_none tag_list
  then Validation.invalid "article" "must contain at least one field"
  else
    Validation.map (fun update -> Update update)
    @@ Validation.map2
         (fun (title, description, body) tag_list ->
           ({ title; description; body; tag_list } : Realworld.article_update))
         (Validation.map3
            (fun title description body -> (title, description, body))
            (Validation.optional
               (Validation.string ~field:"title" [ (nonempty, "can't be blank") ])
               title)
            (Validation.optional
               (Validation.string ~field:"description" [ (nonempty, "can't be blank") ])
               description)
            (Validation.optional
               (Validation.string ~field:"body" [ (nonempty, "can't be blank") ])
               body))
         (match tag_list with
         | None -> Ok None
         | Some values -> Validation.map Option.some (tags values))

let pagination ~limit ~offset =
  let integer ~field ~default ~minimum ~maximum = function
    | None -> Ok default
    | Some raw -> (
        match Int32.of_string_opt raw with
        | Some value
          when Int32.compare value minimum >= 0 && Int32.compare value maximum <= 0 ->
            Ok value
        | _ -> Validation.invalid field "is invalid")
  in
  Validation.map2
    (fun limit offset -> (limit, offset))
    (integer ~field:"limit" ~default:20l ~minimum:1l ~maximum:100l limit)
    (integer ~field:"offset" ~default:0l ~minimum:0l ~maximum:Int32.max_int offset)
