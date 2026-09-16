(* The public endpoint surface: builders that turn a typed specification into an
   [Endpoint.t], plus the router helpers that assemble a list of endpoints. The
   specification types, the GADT invariants, and [compile] live in
   {!Endpoint_compiler}; responses, error policies, and groups live in their own
   modules ({!Response}, {!Policy}, {!Group}) and are not re-exported here. *)
include Endpoint_types
include Endpoint_compiler
open Endpoint_compiler.Internal

(* The success response is one value built by {!Response.json} or {!Response.no_content},
   so a builder has a single [~response] argument and no representation-specific variant.
   The [meth] and body shape pick the operation constructor; the response value picks how
   the success is rendered and documented. *)
let without_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?summary ~operation_id ~response route
    operation =
  let tags, policy, route = Group.Internal.merge group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = Without_body (request, route, operation);
      success = response;
    }

let with_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?max_body_bytes ?summary ~operation_id ~body
    ~response route operation =
  let tags, policy, route = Group.Internal.merge group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_body (request, body, max_body_bytes, route, operation);
      success = response;
    }

let with_optional_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?max_body_bytes ?summary ~operation_id ~body
    ~response route operation =
  let tags, policy, route = Group.Internal.merge group tags policy route in
  compile ?tags ?policy ?description ?deprecated ?summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_optional_body (request, body, max_body_bytes, route, operation);
      success = response;
    }

let get ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
    ~operation_id ~response route operation =
  without_body Get_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?summary ~operation_id ~response route operation

let post_result ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
    ~operation_id ~response route operation =
  without_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?summary ~operation_id ~response route operation

let post ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route operation =
  with_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let put ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route operation =
  with_body Put_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let patch ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route operation =
  with_body Patch_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let post_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation =
  with_optional_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth
    ?request ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let put_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation =
  with_optional_body Put_method ?group ?tags ?policy ?description ?deprecated ~auth
    ?request ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let patch_optional ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route operation =
  with_optional_body Patch_method ?group ?tags ?policy ?description ?deprecated ~auth
    ?request ?max_body_bytes ?summary ~operation_id ~body ~response route operation

let delete ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
    ~operation_id ~response route operation =
  without_body Delete_method ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?summary ~operation_id ~response route operation

module Controller = struct
  module Make (Config : sig
    type context

    val auth : context Authentication.policy
    val group : Group.t option
  end) =
  struct
    let get ?tags ?policy ?description ?deprecated ?request ?summary ~operation_id
        ~response route handler =
      without_body Get_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?summary ~operation_id ~response route handler

    let post_result ?tags ?policy ?description ?deprecated ?request ?summary
        ~operation_id ~response route handler =
      without_body Post_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?summary ~operation_id ~response route handler

    let post ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ~response route handler =
      with_body Post_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler

    let put ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ~response route handler =
      with_body Put_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler

    let patch ?tags ?policy ?description ?deprecated ?request ?max_body_bytes ?summary
        ~operation_id ~body ~response route handler =
      with_body Patch_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler

    let delete ?tags ?policy ?description ?deprecated ?request ?summary ~operation_id
        ~response route handler =
      without_body Delete_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?summary ~operation_id ~response route handler

    let post_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ~response route handler =
      with_optional_body Post_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler

    let put_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ~response route handler =
      with_optional_body Put_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler

    let patch_optional ?tags ?policy ?description ?deprecated ?request ?max_body_bytes
        ?summary ~operation_id ~body ~response route handler =
      with_optional_body Patch_method ?group:Config.group ~auth:Config.auth ?tags ?policy
        ?description ?deprecated ?request ?max_body_bytes ?summary ~operation_id ~body
        ~response route handler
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
