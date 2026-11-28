(* Segment-trie router and endpoint dispatch over [Orest_web.Http]. Supports literal
   segments, [:param] captures (percent-decoded), and trailing [/**] wildcards with
   literal > [:param] > [/**] priority and native HEAD / 405 / 404 handling. *)

open Lwt.Syntax
module String_map = Map.Make (String)

type segment = Literal of string | Param of string | Wildcard

type route = {
  meth : Http.meth option;
  segments : segment list;
  handler : Http.handler;
}

type leaf = { meth : Http.meth option; handler : Http.handler }

type node = {
  literals : node String_map.t;
  params : (string * node) list;
  wildcards : leaf list;
  handlers : leaf list;
}

let empty_node =
  { literals = String_map.empty; params = []; wildcards = []; handlers = [] }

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

let mime_type_of_path path =
  match String.lowercase_ascii (Filename.extension path) with
  | ".html" | ".htm" -> "text/html; charset=utf-8"
  | ".js" | ".mjs" -> "text/javascript; charset=utf-8"
  | ".css" -> "text/css; charset=utf-8"
  | ".json" -> "application/json; charset=utf-8"
  | ".svg" -> "image/svg+xml"
  | ".png" -> "image/png"
  | ".jpg" | ".jpeg" -> "image/jpeg"
  | ".gif" -> "image/gif"
  | ".webp" -> "image/webp"
  | ".ico" -> "image/x-icon"
  | ".woff" -> "font/woff"
  | ".woff2" -> "font/woff2"
  | ".txt" -> "text/plain; charset=utf-8"
  | ".xml" -> "application/xml; charset=utf-8"
  | ".map" -> "application/json; charset=utf-8"
  | _ -> "application/octet-stream"

let safe_relative_segments segments =
  let valid seg =
    (not (String.equal seg ""))
    && (not (String.equal seg "."))
    && (not (String.equal seg ".."))
    && (not (String.contains seg '/'))
    && (not (String.contains seg '\\'))
    && not (String.contains seg '\000')
  in
  let decoded = List.map Uri.pct_decode segments in
  if List.for_all valid decoded then Some decoded else None

let resolve_within ~real_root rel_segments =
  let candidate = List.fold_left Filename.concat real_root rel_segments in
  match Unix.realpath candidate with
  | exception Unix.Unix_error _ -> None
  | resolved ->
      let inside =
        String.equal resolved real_root
        || String.starts_with ~prefix:(real_root ^ Filename.dir_sep) resolved
      in
      if inside then Some resolved else None

let serve_regular_file request path =
  match Unix.stat path with
  | exception Unix.Unix_error _ -> None
  | stat when stat.Unix.st_kind <> Unix.S_REG -> None
  | stat ->
      let etag = Printf.sprintf "\"%x-%x\"" (int_of_float stat.st_mtime) stat.st_size in
      let response =
        match Http.header request "If-None-Match" with
        | Some inm when Conditional_get.matches ~if_none_match:inm etag ->
            Http.empty ~headers:[ ("ETag", etag) ] `Not_Modified
        | _ ->
            let body = In_channel.with_open_bin path In_channel.input_all in
            Http.bytes ~status:`OK
              ~headers:[ ("ETag", etag) ]
              ~content_type:(mime_type_of_path path) body
      in
      Some response

let static ?(index = "index.html") ?spa_fallback ~root prefix =
  let prefix_segments = split_path prefix in
  let pattern =
    match prefix_segments with
    | [] -> "/**"
    | segs -> "/" ^ String.concat "/" segs ^ "/**"
  in
  let rec strip_prefix p s =
    match (p, s) with
    | [], rest -> Some rest
    | a :: pa, b :: sb when String.equal a b -> strip_prefix pa sb
    | _ -> None
  in
  let handler request =
    match Unix.realpath root with
    | exception Unix.Unix_error _ -> Lwt.return (Http.empty `Not_Found)
    | real_root -> (
        let req_segments = split_path (Http.path request) in
        let served =
          match strip_prefix prefix_segments req_segments with
          | None -> None
          | Some rel -> (
              match safe_relative_segments rel with
              | None -> None
              | Some rel -> (
                  let target =
                    match resolve_within ~real_root rel with
                    | Some p -> (
                        match Unix.stat p with
                        | { Unix.st_kind = Unix.S_DIR; _ } ->
                            resolve_within ~real_root (rel @ [ index ])
                        | _ -> Some p
                        | exception Unix.Unix_error _ -> None)
                    | None -> None
                  in
                  match target with
                  | Some p -> serve_regular_file request p
                  | None -> None))
        in
        match served with
        | Some response -> Lwt.return response
        | None -> (
            match spa_fallback with
            | None -> Lwt.return (Http.empty `Not_Found)
            | Some fallback -> (
                match safe_relative_segments (split_path fallback) with
                | None -> Lwt.return (Http.empty `Not_Found)
                | Some fb_segs -> (
                    match resolve_within ~real_root fb_segs with
                    | Some p -> (
                        match serve_regular_file request p with
                        | Some response -> Lwt.return response
                        | None -> Lwt.return (Http.empty `Not_Found))
                    | None -> Lwt.return (Http.empty `Not_Found)))))
  in
  get pattern handler

let rec upsert_param name f = function
  | [] -> [ (name, f empty_node) ]
  | (n, child) :: rest when String.equal n name -> (n, f child) :: rest
  | entry :: rest -> entry :: upsert_param name f rest

let rec insert node segments leaf =
  match segments with
  | [] -> { node with handlers = node.handlers @ [ leaf ] }
  | [ Wildcard ] -> { node with wildcards = node.wildcards @ [ leaf ] }
  | Literal seg :: rest ->
      let child =
        Option.value (String_map.find_opt seg node.literals) ~default:empty_node
      in
      let child = insert child rest leaf in
      { node with literals = String_map.add seg child node.literals }
  | Param name :: rest ->
      let params =
        upsert_param name (fun child -> insert child rest leaf) node.params
      in
      { node with params }
  | Wildcard :: _ -> { node with wildcards = node.wildcards @ [ leaf ] }

let build_trie routes =
  List.fold_left
    (fun root route ->
      insert root route.segments { meth = route.meth; handler = route.handler })
    empty_node routes

let find_handler ~head_falls_back_to_get req_meth leaves =
  let exact =
    List.find_map
      (fun leaf ->
        match leaf.meth with
        | None -> Some leaf.handler
        | Some m when m = req_meth -> Some leaf.handler
        | Some _ -> None)
      leaves
  in
  match exact with
  | Some _ -> exact
  | None when head_falls_back_to_get && req_meth = `HEAD ->
      List.find_map
        (fun leaf -> match leaf.meth with Some `GET -> Some leaf.handler | _ -> None)
        leaves
  | None -> None

let rec match_trie ~head_falls_back_to_get req_meth node segments params =
  let exact =
    match segments with
    | [] -> (
        match find_handler ~head_falls_back_to_get req_meth node.handlers with
        | Some handler -> Some (handler, List.rev params)
        | None -> None)
    | seg :: rest -> (
        let literal_match =
          match String_map.find_opt seg node.literals with
          | None -> None
          | Some child -> match_trie ~head_falls_back_to_get req_meth child rest params
        in
        match literal_match with
        | Some _ -> literal_match
        | None ->
            let decoded = lazy (Uri.pct_decode seg) in
            List.find_map
              (fun (name, child) ->
                match_trie ~head_falls_back_to_get req_meth child rest
                  ((name, Lazy.force decoded) :: params))
              node.params)
  in
  match exact with
  | Some _ -> exact
  | None -> (
      match find_handler ~head_falls_back_to_get req_meth node.wildcards with
      | Some handler -> Some (handler, List.rev params)
      | None -> None)

(* Collect every method registered on non-wildcard leaves matching [segments], so an
   unsupported method on a known path answers 405 with a canonical [Allow] header. *)
let rec collect_allowed_methods node segments acc =
  match segments with
  | [] -> List.fold_left (fun acc leaf -> leaf.meth :: acc) acc node.handlers
  | seg :: rest ->
      let acc =
        match String_map.find_opt seg node.literals with
        | None -> acc
        | Some child -> collect_allowed_methods child rest acc
      in
      List.fold_left
        (fun acc (_, child) -> collect_allowed_methods child rest acc)
        acc node.params

let canonical_methods : Http.meth list =
  [ `GET; `HEAD; `POST; `PUT; `PATCH; `DELETE; `OPTIONS ]

let allowed_names ~head_falls_back_to_get methods =
  let has m = List.exists (function Some x -> x = m | None -> false) methods in
  let standard =
    List.filter_map
      (fun m ->
        if has m || (head_falls_back_to_get && m = `HEAD && has `GET) then
          Some (Http.method_to_string m)
        else None)
      canonical_methods
  in
  let extras =
    List.filter_map
      (function Some (`Other name) -> Some name | Some _ | None -> None)
      methods
    |> List.sort_uniq String.compare
  in
  standard @ extras

let default_not_found _request = Lwt.return (Http.empty `Not_Found)

let router ?(not_found = default_not_found) ?method_not_allowed
    ?(head_falls_back_to_get = false) routes =
  let trie = build_trie routes in
  fun request ->
    let req_meth = Http.meth request in
    let path_segments = split_path (Http.path request) in
    match match_trie ~head_falls_back_to_get req_meth trie path_segments [] with
    | Some (handler, params) ->
        let request =
          match params with
          | [] -> request
          | params -> Http.with_path_params request params
        in
        handler request
    | None -> (
        match method_not_allowed with
        | None -> not_found request
        | Some reject -> (
            match collect_allowed_methods trie path_segments [] with
            | [] -> not_found request
            | methods ->
                let names = allowed_names ~head_falls_back_to_get methods in
                reject names request))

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
