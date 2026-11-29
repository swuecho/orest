(* Print the canonical skeleton for a new DTO or endpoint.

   The checks enforce the shape of what is already in the tree; this makes the shape a
   form to fill, so a new declaration starts from the conventions instead of
   rediscovering them. The output is printed, not written: a skeleton that does not
   compile would break `make check`, and the point is to have the author place it. *)

let capitalize name =
  if String.length name = 0 then name
  else
    String.make 1 (Char.uppercase_ascii name.[0])
    ^ String.sub name 1 (String.length name - 1)

(* [GetWidget] -> [get_widget], [WidgetDTO] -> [widget_dto]. *)
let snake_case name =
  let buffer = Buffer.create (String.length name + 8) in
  String.iteri
    (fun index character ->
      if character >= 'A' && character <= 'Z' then begin
        if index > 0 && Buffer.length buffer > 0 then Buffer.add_char buffer '_';
        Buffer.add_char buffer (Char.lowercase_ascii character)
      end
      else if
        (character >= 'a' && character <= 'z') || (character >= '0' && character <= '9')
      then Buffer.add_char buffer character
      else if Buffer.length buffer > 0 then Buffer.add_char buffer '_')
    name;
  Buffer.contents buffer

(* [getWidget] -> ("get", "Widget"): the leading lower-case verb and the resource. *)
let split_operation operation_id =
  let length = String.length operation_id in
  let rec verb_end index =
    if index < length && operation_id.[index] >= 'a' && operation_id.[index] <= 'z' then
      verb_end (index + 1)
    else index
  in
  let index = verb_end 0 in
  if index = 0 || index = length then ("get", capitalize operation_id)
  else (String.sub operation_id 0 index, String.sub operation_id index (length - index))

let dto name =
  let pascal = capitalize name in
  let snake = snake_case name in
  Printf.sprintf
    {|(* The wire types for %s, for the feature module (such as starter/src/notes.ml).

   [response_codec] alone derives the JSON conversion, the schema, and
   [%s_response]; [request_codec] alone derives a strict decoder, the schema, and
   [create_%s_codec]. Validate fields inline with [@parse]/[@validate] or via
   [Api_codec.Request.and_then]. See docs/product/dto-convention.md. *)

type %s = { id : int; name : string }
[@@deriving response_codec]
[@@openapi.component "%s"]
[@@openapi.rename_all "camelCase"]

type create_%s = { name : string }
[@@deriving request_codec]
[@@openapi.component "Create%sRequest"]
[@@openapi.rename_all "camelCase"]
|}
    pascal snake snake snake pascal snake pascal

let endpoint operation_id =
  let verb, resource = split_operation operation_id in
  (* [listWidgets] lists the [Widget] resource. *)
  let resource =
    if String.equal verb "list" && String.ends_with ~suffix:"s" resource then
      String.sub resource 0 (String.length resource - 1)
    else resource
  in
  let snake = snake_case resource in
  let id = snake ^ "_id" in
  let path = Printf.sprintf {|Route.(root / "%ss"|} snake in
  let spec, handler =
    match verb with
    | "list" ->
        ( Printf.sprintf
            {|Spec.get ~tags ~operation_id:"%s"
         ~response:(Response.json (Api_codec.Response.list %s_response))
         ~security:Authentication.Security.public
         %s)|}
            operation_id snake path,
          "(fun () -> App_effect.return [])" )
    | "create" | "post" ->
        ( Printf.sprintf
            {|Spec.post ~tags ~operation_id:"%s" ~body:create_%s_codec
         ~response:(Response.json ~status:`Created %s_response)
         ~security:Authentication.Security.public
         %s)|}
            operation_id snake snake path,
          Printf.sprintf {|(fun () (_input : create_%s) -> not_found ())|} snake )
    | "update" | "put" ->
        ( Printf.sprintf
            {|Spec.put ~tags ~operation_id:"%s" ~body:create_%s_codec
         ~response:(Response.json %s_response)
         ~security:Authentication.Security.public
         %s /: %s)|}
            operation_id snake snake path id,
          Printf.sprintf {|(fun _id () (_input : create_%s) -> not_found ())|} snake )
    | "delete" ->
        ( Printf.sprintf
            {|Spec.delete ~tags ~operation_id:"%s" ~response:(Response.no_content ())
         ~security:Authentication.Security.public
         %s /: %s)|}
            operation_id path id,
          "(fun _id () -> not_found ())" )
    | _ ->
        ( Printf.sprintf
            {|Spec.get ~tags ~operation_id:"%s" ~response:(Response.json %s_response)
         ~security:Authentication.Security.public
         %s /: %s)|}
            operation_id snake path id,
          "(fun _id () -> not_found ())" )
  in
  let uses_id = not (List.mem verb [ "list"; "create"; "post" ]) in
  let uses_not_found = not (String.equal verb "list") in
  let helpers =
    (if uses_id then
       Printf.sprintf
         "let %s = Route.param ~name:\"id\" ~description:\"%s identifier\" \
          Scalar_codec.int\n"
         id resource
     else "")
    ^
    if uses_not_found then
      Printf.sprintf "let not_found () = App_effect.fail (App_error.Not_found \"%s\")\n"
        snake
    else ""
  in
  Printf.sprintf
    {|(* The %s endpoint, for the feature's endpoint list. It uses the wire types from
   `make new-dto name=%s`. A public endpoint's handler takes the route's arguments,
   then the authentication context ([()] here), then the body; swap
   [Authentication.public] for a bearer policy to require a token, as the starter's
   [writer] does. Replace the handler's body with the real work. *)

let tags = [ "%ss" ]
%s
let %s =
  Endpoint.implement ~auth:Authentication.public
    (%s)
    %s
|}
    operation_id resource resource helpers (snake_case operation_id) spec handler
