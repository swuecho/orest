(* The public endpoint surface: builders that turn a typed specification into an
   [Endpoint.t], plus the router helpers that assemble a list of endpoints. The
   specification types, the GADT invariants, and [compile] live in
   {!Endpoint_compiler}; responses, error policies, and groups live in their own
   modules. All are re-exported here so [Endpoint] keeps its whole API. *)
include Endpoint_types
include Endpoint_response
include Endpoint_policy
include Endpoint_group
include Endpoint_compiler
open Endpoint_compiler.Internal

let no_request = Request_decoder.succeed ()

(* The common success response is just a codec. A caller that needs a custom description
   or emitted headers passes a fully built [?response ?output ?response_description ?status] instead; exactly one is required,
   and construction fails fast when neither is given. *)
let resolve_json_response ?response ?output ?response_description ?status () =
  match (response, output) with
  | Some response, _ -> response
  | None, Some codec -> json_response ?status ?description:response_description codec
  | None, None ->
      invalid_arg
        "Endpoint: pass ~output:<codec> (or a full ~response) for the success response"

let json_without_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?summary ~operation_id ?response ?output
    ?response_description ?status route operation =
  let response =
    resolve_json_response ?response ?output ?response_description ?status ()
  in
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = Without_body (request, route, operation);
      representation = Json_output response;
    }

let json_with_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?max_body_bytes ?summary ~operation_id ~body
    ?response ?output ?response_description ?status route operation =
  let response =
    resolve_json_response ?response ?output ?response_description ?status ()
  in
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_body (request, body, max_body_bytes, route, operation);
      representation = Json_output response;
    }

let json_with_optional_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?max_body_bytes ?summary ~operation_id ~body
    ?response ?output ?response_description ?status route operation =
  let response =
    resolve_json_response ?response ?output ?response_description ?status ()
  in
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_optional_body (request, body, max_body_bytes, route, operation);
      representation = Json_output response;
    }

module Json = struct
  let get ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
      ~operation_id ?response ?output ?response_description ?status path operation =
    json_without_body Get_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?summary ~operation_id ?response ?output ?response_description ?status
      path operation

  let post_result ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
      ~operation_id ?response ?output ?response_description ?status path operation =
    json_without_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?summary ~operation_id ?response ?output ?response_description ?status
      path operation

  let post ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
      ?summary ~operation_id ~body ?response ?output ?response_description ?status path
      operation =
    json_with_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let put ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
      ?summary ~operation_id ~body ?response ?output ?response_description ?status path
      operation =
    json_with_body Put_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let patch ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
      ?summary ~operation_id ~body ?response ?output ?response_description ?status path
      operation =
    json_with_body Patch_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let post_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
      ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation =
    json_with_optional_body Post_method ?group ?tags ?policy ?description ?deprecated
      ~auth ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let put_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
      ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation =
    json_with_optional_body Put_method ?group ?tags ?policy ?description ?deprecated
      ~auth ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let patch_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
      ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation =
    json_with_optional_body Patch_method ?group ?tags ?policy ?description ?deprecated
      ~auth ?request ?max_body_bytes ?summary ~operation_id ~body ?response ?output
      ?response_description ?status path operation

  let delete ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
      ~operation_id ?response ?output ?response_description ?status path operation =
    json_without_body Delete_method ?group ?tags ?policy ?description ?deprecated ~auth
      ?request ?summary ~operation_id ?response ?output ?response_description ?status
      path operation
end

module No_content = struct
  let make meth ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?(request = Request_decoder.no_input) ?summary ~operation_id route operation =
    let tags, policy, route = grouped group tags policy route in
    compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
      {
        meth;
        authentication = Policy auth;
        operation = Without_body_no_content (request, route, operation);
        representation = Empty_output (Option.value ~default:[] headers);
      }

  let get ?group ?tags ?policy ?headers ?description ?deprecated ~auth ?request ?summary
      ~operation_id route operation =
    make Get_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?request ?summary ~operation_id route operation

  let post ?group ?tags ?policy ?headers ?description ?deprecated ~auth ?request
      ?summary ~operation_id route operation =
    make Post_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?request ?summary ~operation_id route operation

  let put ?group ?tags ?policy ?headers ?description ?deprecated ~auth ?request ?summary
      ~operation_id route operation =
    make Put_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?request ?summary ~operation_id route operation

  let patch ?group ?tags ?policy ?headers ?description ?deprecated ~auth ?request
      ?summary ~operation_id route operation =
    make Patch_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?request ?summary ~operation_id route operation

  let delete ?group ?tags ?policy ?headers ?description ?deprecated ~auth ?request
      ?summary ~operation_id route operation =
    make Delete_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ?request ?summary ~operation_id route operation
end

module Controller = struct
  module Make (Config : sig
    type context

    val auth : context Authentication.policy
    val group : group option
  end) =
  struct
    let get ?tags ?policy ?description ?deprecated ?request ?summary ~operation_id
        ?response ?output ?response_description ?status route handler =
      Json.get ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?summary ~operation_id ?response ?output
        ?response_description ?status route handler

    let post_result ?tags ?policy ?description ?deprecated ?request ?summary
        ~operation_id ?response ?output ?response_description ?status route handler =
      Json.post_result ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?summary ~operation_id ?response ?output
        ?response_description ?status route handler

    let post ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ?response ?output ?response_description ?status route
        handler =
      Json.post ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body ?response
        ?output ?response_description ?status route handler

    let put ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ?response ?output ?response_description ?status route
        handler =
      Json.put ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body ?response
        ?output ?response_description ?status route handler

    let patch ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ?response ?output ?response_description ?status route
        handler =
      Json.patch ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body ?response
        ?output ?response_description ?status route handler

    let delete ?tags ?policy ?description ?deprecated ?request ?summary ~operation_id
        ?response ?output ?response_description ?status route handler =
      Json.delete ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?summary ~operation_id ?response ?output
        ?response_description ?status route handler

    let delete_no_content ?tags ?policy ?headers ?description ?deprecated ?request
        ?summary ~operation_id route handler =
      No_content.delete ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ?request ?summary ~operation_id route handler

    let post_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ?response ?output ?response_description ?status
        route handler =
      Json.post_optional ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ?response ?output ?response_description ?status route handler

    let put_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ?response ?output ?response_description ?status
        route handler =
      Json.put_optional ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body ?response
        ?output ?response_description ?status route handler

    let patch_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ?response ?output ?response_description ?status
        route handler =
      Json.patch_optional ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ?response ?output ?response_description ?status route handler

    let get_no_content ?tags ?policy ?headers ?description ?deprecated ?request ?summary
        ~operation_id route handler =
      No_content.get ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ?request ?summary ~operation_id route handler

    let post_no_content ?tags ?policy ?headers ?description ?deprecated ?request
        ?summary ~operation_id route handler =
      No_content.post ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ?request ?summary ~operation_id route handler

    let put_no_content ?tags ?policy ?headers ?description ?deprecated ?request ?summary
        ~operation_id route handler =
      No_content.put ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ?request ?summary ~operation_id route handler

    let patch_no_content ?tags ?policy ?headers ?description ?deprecated ?request
        ?summary ~operation_id route handler =
      No_content.patch ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ?request ?summary ~operation_id route handler
  end
end

let dream_route endpoint =
  match endpoint.contract.meth with
  | `GET -> Dream.get endpoint.contract.path endpoint.handler
  | `POST -> Dream.post endpoint.contract.path endpoint.handler
  | `PUT -> Dream.put endpoint.contract.path endpoint.handler
  | `PATCH -> Dream.patch endpoint.contract.path endpoint.handler
  | `DELETE -> Dream.delete endpoint.contract.path endpoint.handler

(* Two endpoints on one method and path shadow each other in the router, and two sharing
   an operation id collide in the OpenAPI document. Both are silent at runtime, so they
   are rejected whenever an endpoint list is assembled into routes or contracts. *)
let check_unique endpoints =
  let describe (endpoint : t) =
    Printf.sprintf "%s %s (%s)"
      (String.uppercase_ascii (Openapi_document.method_name endpoint.contract.meth))
      endpoint.contract.path endpoint.contract.operation_id
  in
  let conflict kind endpoint previous =
    invalid_arg
      (Printf.sprintf "duplicate %s: %s conflicts with %s" kind (describe endpoint)
         (describe previous))
  in
  let rec loop routes operation_ids = function
    | [] -> ()
    | (endpoint : t) :: rest ->
        let route = (endpoint.contract.meth, endpoint.contract.path) in
        Option.iter (conflict "route" endpoint) (List.assoc_opt route routes);
        Option.iter
          (conflict "operation id" endpoint)
          (List.assoc_opt endpoint.contract.operation_id operation_ids);
        loop ((route, endpoint) :: routes)
          ((endpoint.contract.operation_id, endpoint) :: operation_ids)
          rest
  in
  loop [] [] endpoints

let dream_routes endpoints =
  check_unique endpoints;
  List.map dream_route endpoints

let contract endpoint = endpoint.contract

let contracts endpoints =
  check_unique endpoints;
  List.map contract endpoints

let handler endpoint = endpoint.handler
