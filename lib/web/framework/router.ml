(* Router fallbacks for a list of endpoints: HEAD mirrors GET, a known path with an
   unsupported method answers 405 with an [Allow] header, and any other path answers
   404. All are rendered by the server's error responder so clients always receive the
   documented error shape instead of Dream's HTML defaults. *)

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t

let http_methods : Api_contract.http_method list =
  [ `GET; `POST; `PUT; `PATCH; `DELETE ]

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let register_method method_ pattern handler =
  match method_ with
  | `GET -> Dream.get pattern handler
  | `POST -> Dream.post pattern handler
  | `PUT -> Dream.put pattern handler
  | `PATCH -> Dream.patch pattern handler
  | `DELETE -> Dream.delete pattern handler

(* Group every endpoint's contract by path so a request to a known path with an
   unsupported method can answer 405 and list the methods that are available, instead of
   falling through to Dream's empty 404. *)
let paths_with_methods endpoints =
  List.fold_left
    (fun paths (endpoint : Endpoint.t) ->
      let operation = Endpoint.contract endpoint in
      let methods = Option.value ~default:[] (List.assoc_opt operation.path paths) in
      if List.mem operation.meth methods then paths
      else
        (operation.path, operation.meth :: methods)
        :: List.remove_assoc operation.path paths)
    [] endpoints

let method_not_allowed ~error_responder names request =
  let open Lwt.Syntax in
  let* response = error_responder request (App_error.Method_not_allowed names) in
  Dream.add_header response "Allow" (String.concat ", " names);
  Lwt.return response

(* [HEAD] is available wherever [GET] is, so [Allow] names it there. *)
let allowed_names used =
  List.concat_map
    (fun method_ ->
      if List.mem method_ used then
        method_name method_ :: (if method_ = `GET then [ "HEAD" ] else [])
      else [])
    http_methods

let method_not_allowed_routes ~error_responder endpoints =
  paths_with_methods endpoints
  |> List.concat_map (fun (path, used) ->
      let names = allowed_names used in
      let reject request = method_not_allowed ~error_responder names request in
      List.filter_map
        (fun method_ ->
          if List.mem method_ used then None
          else Some (register_method method_ path reject))
        http_methods
      @ if List.mem `GET used then [] else [ Dream.head path reject ])

(* HEAD reuses the compiled GET handler of the same path; the server strips the body,
   so this only has to make Dream match the request. *)
let head_routes endpoints =
  List.filter_map
    (fun endpoint ->
      let operation = Endpoint.contract endpoint in
      if operation.meth = `GET then
        Some (Dream.head operation.path (Endpoint.handler endpoint))
      else None)
    endpoints

let route_not_found ~error_responder request =
  error_responder request (App_error.Not_found "route")

let fallback_routes ~error_responder endpoints =
  head_routes endpoints
  @ method_not_allowed_routes ~error_responder endpoints
  @ [ Dream.any "/**" (route_not_found ~error_responder) ]
