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

let dto name =
  let pascal = capitalize name in
  let snake = snake_case name in
  Printf.sprintf
    {|(* lib/web/<feature>/%s_dto.ml

   A response type derives [response_codec], which emits [<name>_response]; a request
   body derives [request_codec] and pairs with a [validate_<name>] function. See
   docs/product/dto-convention.md. *)

type %s = {
  id : Id.t; [@openapi.brand "%sId"]
  name : string;
}
[@@deriving to_yojson, openapi_schema, response_codec] [@@openapi.component "%s"]

type create_%s = { name : string }
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "Create%sRequest"]

(* Next steps
   1. Add [%sId] and [as%sId] to ui/src/api/ids.ts (one line each).
   2. Export the request codec from the feature module.
   3. Run `make check`; the contract and route index update together. *)|}
    snake snake pascal pascal snake pascal pascal pascal

let endpoint operation_id =
  let snake = snake_case operation_id in
  Printf.sprintf
    {|(* An endpoint in a feature controller. [Api] is
   [Endpoint.Controller.Make (Config)]; the functor fixes the auth policy, the shared
   [group] prefix, and the tag, and [actor] projects the authenticated principal. *)

let id =
  Route.param ~name:"id" Request_decoder.Codec.id

(* Defined with the controller's other handlers, before the endpoint list. *)
let %s id context =
  let open App_effect.Syntax in
  let* widget = service.get ~actor:(actor context) id in
  App_effect.return (Widget_service.to_dto widget)

(* The handler is referenced from the endpoint list. The summary is derived from the
   operation id and the response description from the codec's component, so pass
   [~summary] or [~description] only when the defaults read wrong. *)
Api.get
  Route.(root / "widgets" /: id)
  %s
  ~operation_id:"%s"
  ~response:(Response.json Widget_dto.widget_codec)

(* Next steps
   1. Add the handler with the controller's other handlers, and the element to its
      endpoint list, then add the operation to the controller's .mli.
   2. Run `make check`; contract/routes.md and the baseline are regenerated together. *)|}
    snake snake operation_id

let () =
  let usage = "scaffold (dto <Name> | endpoint <operationId>)" in
  match Array.to_list Sys.argv with
  | [ _; "dto"; name ] -> print_string (dto name)
  | [ _; "endpoint"; operation_id ] -> print_string (endpoint operation_id)
  | _ ->
      Printf.eprintf "usage: %s\n" usage;
      exit 2
