(* The only module where a Dream request becomes an [Http.request] and an
   [Http.response] becomes a Dream response. *)

open Lwt.Syntax

let json_body_limit : int Dream.field =
  Dream.new_field ~name:"json_body_limit" ~show_value:string_of_int ()

let limit_json_body ~max_bytes inner request =
  Dream.set_field request json_body_limit max_bytes;
  inner request

let body request =
  let stream = Dream.body_stream request in
  { Http.read = (fun () -> Dream.read stream); close = (fun () -> Dream.close stream) }

let http_request ?(path_params = []) request =
  Http.request ~headers:(Dream.all_headers request) ~query:(Dream.all_queries request)
    ~path_params ?request_id:(Request_id.current request)
    ?body_limit:(Dream.field request json_body_limit)
    ~body:(body request) ()

let dream_response (response : Http.response) =
  Dream.response ~status:response.status ~headers:response.headers response.body

(* A handler called without a router has no matched parameters. Leaving one out lets the
   route report it as missing instead of Dream raising outside the endpoint's
   exception boundary. *)
let matched_parameters names request =
  List.filter_map
    (fun name ->
      match Dream.param request name with
      | value -> Some (name, value)
      | exception Failure _ -> None)
    names

let handler endpoint =
  let contract = Endpoint.contract endpoint in
  let names =
    List.filter_map
      (fun (parameter : Api_contract.parameter) ->
        match parameter.location with
        | `Path -> Some parameter.name
        | `Query | `Header -> None)
      contract.parameters
  in
  fun request ->
    Endpoint_operation.set request ~operation_id:contract.operation_id
      ~route:contract.path;
    let path_params = matched_parameters names request in
    let+ response = Endpoint.handle endpoint (http_request ~path_params request) in
    dream_response response

let route endpoint =
  let contract = Endpoint.contract endpoint in
  let handler = handler endpoint in
  match contract.meth with
  | `GET -> Dream.get contract.path handler
  | `POST -> Dream.post contract.path handler
  | `PUT -> Dream.put contract.path handler
  | `PATCH -> Dream.patch contract.path handler
  | `DELETE -> Dream.delete contract.path handler

let routes endpoints =
  Endpoint.check_unique endpoints;
  List.map route endpoints

let respond_error policy request error =
  Lwt.return
    (dream_response (Error_policy.respond_error policy (http_request request) error))

let guard policy ~component ~operation handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn ->
          respond_error policy request
            (App_error.infrastructure_failure ~component ~operation
               ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)))
