(* Flat segment router and endpoint dispatch over [Orest_web.Http]. Supports literal
   segments, [:param] captures (percent-decoded), and trailing [/**] wildcards. *)

open Lwt.Syntax

type segment = Literal of string | Param of string | Wildcard

type route = {
  meth : Http.meth option;
  segments : segment list;
  handler : Http.handler;
}

let split_path path =
  String.split_on_char '/' path |> List.filter (fun s -> not (String.equal s ""))

let parse_pattern pattern =
  split_path pattern
  |> List.map (fun seg ->
      if String.equal seg "**" then Wildcard
      else if String.length seg > 1 && seg.[0] = ':' then
        Param (String.sub seg 1 (String.length seg - 1))
      else Literal seg)

let make_route meth pattern handler =
  { meth; segments = parse_pattern pattern; handler }

let get pattern handler = make_route (Some `GET) pattern handler
let post pattern handler = make_route (Some `POST) pattern handler
let put pattern handler = make_route (Some `PUT) pattern handler
let patch pattern handler = make_route (Some `PATCH) pattern handler
let delete pattern handler = make_route (Some `DELETE) pattern handler
let head pattern handler = make_route (Some `HEAD) pattern handler
let options pattern handler = make_route (Some `OPTIONS) pattern handler
let any pattern handler = make_route None pattern handler

let match_segments pattern_segments path_segments =
  let rec loop acc pats segs =
    match (pats, segs) with
    | [ Wildcard ], _ -> Some (List.rev acc)
    | [], [] -> Some (List.rev acc)
    | Literal expected :: rest_p, actual :: rest_s ->
        if String.equal expected actual then loop acc rest_p rest_s else None
    | Param name :: rest_p, actual :: rest_s ->
        loop ((name, Uri.pct_decode actual) :: acc) rest_p rest_s
    | _ -> None
  in
  loop [] pattern_segments path_segments

let method_matches route_meth req_meth =
  match route_meth with None -> true | Some m -> m = req_meth

let default_not_found _request = Lwt.return (Http.empty `Not_Found)

let router ?(not_found = default_not_found) routes request =
  let req_meth = Http.meth request in
  let path_segments = split_path (Http.path request) in
  let rec dispatch = function
    | [] -> not_found request
    | route :: rest -> (
        if not (method_matches route.meth req_meth) then dispatch rest
        else
          match match_segments route.segments path_segments with
          | None -> dispatch rest
          | Some params ->
              let request =
                match params with
                | [] -> request
                | params -> Http.with_path_params request params
              in
              route.handler request)
  in
  dispatch routes

let handler endpoint =
  let contract = Endpoint.contract endpoint in
  fun request ->
    Endpoint_operation.set request ~operation_id:contract.operation_id
      ~route:contract.path;
    Endpoint.handle endpoint request

let route_of_endpoint endpoint =
  let contract = Endpoint.contract endpoint in
  let h = handler endpoint in
  match contract.meth with
  | `GET -> get contract.path h
  | `POST -> post contract.path h
  | `PUT -> put contract.path h
  | `PATCH -> patch contract.path h
  | `DELETE -> delete contract.path h

let routes endpoints =
  Endpoint.check_unique endpoints;
  List.map route_of_endpoint endpoints

let http_methods : Api_contract.http_method list =
  [ `GET; `POST; `PUT; `PATCH; `DELETE ]

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let register_method method_ pattern h =
  match method_ with
  | `GET -> get pattern h
  | `POST -> post pattern h
  | `PUT -> put pattern h
  | `PATCH -> patch pattern h
  | `DELETE -> delete pattern h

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
  let+ response = error_responder request (App_error.Method_not_allowed names) in
  Http.add_header response "Allow" (String.concat ", " names)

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
      @ if List.mem `GET used then [] else [ head path reject ])

let head_routes endpoints =
  List.filter_map
    (fun endpoint ->
      let operation = Endpoint.contract endpoint in
      if operation.meth = `GET then Some (head operation.path (handler endpoint))
      else None)
    endpoints

let route_not_found ~error_responder request =
  error_responder request (App_error.Not_found "route")

let fallback_routes ~error_responder endpoints =
  head_routes endpoints
  @ method_not_allowed_routes ~error_responder endpoints
  @ [ any "/**" (route_not_found ~error_responder) ]

let respond_error policy request error =
  Lwt.return (Error_policy.respond_error policy request error)

let guard policy ~component ~operation inner request =
  Lwt.catch
    (fun () -> inner request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          respond_error policy request
            (App_error.infrastructure_failure ~component ~operation
               ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)))

let limit_json_body ~max_bytes inner request =
  inner (Http.with_body_limit request max_bytes)

let idempotency_store store inner request = inner (Http.with_idempotency request store)

let query_of_uri uri =
  Uri.query uri
  |> List.concat_map (fun (name, values) ->
      match values with
      | [] -> [ (name, "") ]
      | values -> List.map (fun value -> (name, value)) values)

let transport (handler : Http.handler) (request : Api_client.request) =
  match Http.string_to_method request.method_ with
  | `Other _ -> Lwt.return (Error ("unsupported method " ^ request.method_))
  | meth ->
      let uri = Uri.of_string request.url in
      let target = match Uri.path_and_query uri with "" -> "/" | target -> target in
      let has_host =
        List.exists
          (fun (name, _) -> String.equal (String.lowercase_ascii name) "host")
          request.headers
      in
      let headers =
        if has_host then request.headers
        else ("Host", Uri.host_with_default uri) :: request.headers
      in
      let http_req =
        Http.request ~meth ~target ~headers ~query:(query_of_uri uri)
          ~body:(Http.string_body (Option.value request.body ~default:""))
          ()
      in
      let* response = handler http_req in
      let+ body = Http.read_response_body response in
      Ok
        {
          Api_client.status = Http.status_to_int response.status;
          headers = response.headers;
          body;
        }
