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
    {|(* lib/api/%s_dto.ml

   A response type derives [response_codec], which emits [<name>_response]; a request
   body derives [request_codec] and validates fields inline with [@parse]/[@validate]
   or via [Api_codec.Request.and_then]. See docs/product/dto-convention.md. *)

type %s = {
  id : Id.t; [@openapi.brand "%sId"]
  name : string;
}
[@@deriving response_codec]
[@@openapi.component "%s"]
[@@openapi.rename_all "camelCase"]

type create_%s = { name : string }
[@@deriving request_codec]
[@@openapi.component "Create%sRequest"]
[@@openapi.rename_all "camelCase"]

(* Next steps
   1. Add [%sId] and [as%sId] to ui/src/api/ids.ts (one line each).
   2. Use [%s_response] and [create_%s_codec] in lib/api/%s_api.ml.
   3. Run `make check`; the contract and route index update together. *)|}
    snake snake pascal pascal snake pascal pascal pascal snake snake snake

let endpoint operation_id =
  let snake = snake_case operation_id in
  Printf.sprintf
    {|(* 1. The spec, in the feature's lib/api/widget_api.ml. It describes the operation
   for the server, the contract tools, and clients. The summary is derived from the
   operation id and the response description from the codec's component, so pass
   [~summary] or [~description] only when the defaults read wrong. *)

let id = Route.param ~name:"id" Scalar_codec.id

let %s () =
  Spec.get ~tags ~security:Api_security.bearer.required ~operation_id:"%s"
    ~response:(Response.json Widget_dto.widget_codec)
    Route.(root / "api" / "widgets" /: id)

(* 2. Its declaration in lib/api/widget_api.mli. A spec is a [unit ->] function, so
   the server and a client can each instantiate its route's result type. *)

val %s : unit -> (int64 -> 'r, 'r, 'ret, Widget.t, Widget_dto.widget) Spec.no_body

(* 3. The handler and the deferred endpoint, in the feature controller's [endpoints].
   A handler takes the service first, then the route's arguments, the authentication
   context, and — for body methods — the validated body. *)

let %s service id actor =
  let open App_effect.Syntax in
  let* widget = Widget_service.get service ~actor id in
  App_effect.return (Widget_service.to_dto widget)

Endpoint.defer_with_policy (Widget_api.%s ()) %s

(* Next step
   Run `make check`. The contract is read from the controllers, so the operation is in
   it as soon as it is implemented; `make contract-baseline` refreshes the goldens. *)|}
    snake operation_id snake snake snake snake
