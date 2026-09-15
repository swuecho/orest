(* The runtime half of the contract-driven client. It builds one HTTP exchange from an
   [Api_contract.operation] and interprets the response. Code generation (see
   [Client_generator]) is a thin, typed facade over [call]/[call_json]/[call_unit]. *)

type request = {
  method_ : string;
  url : string;
  headers : (string * string) list;
  body : string option;
}

type response = { status : int; headers : (string * string) list; body : string }
type transport = request -> (response, string) result Lwt.t

type error =
  | Unknown_operation of { operation_id : string }
  | Transport of { operation_id : string; diagnostic : string }
  | Missing_parameter of { operation_id : string; name : string; location : string }
  | Unexpected_status of { operation_id : string; status : int; body : string }
  | Invalid_response of { operation_id : string; message : string }

let location_name : Api_contract.parameter_location -> string = function
  | `Path -> "path"
  | `Query -> "query"
  | `Header -> "header"

let pp_error formatter = function
  | Unknown_operation { operation_id } ->
      Format.fprintf formatter "unknown operation %S" operation_id
  | Transport { operation_id; diagnostic } ->
      Format.fprintf formatter "%s: transport failure: %s" operation_id diagnostic
  | Missing_parameter { operation_id; name; location } ->
      Format.fprintf formatter "%s: missing %s parameter %S" operation_id location name
  | Unexpected_status { operation_id; status; body } ->
      Format.fprintf formatter "%s: unexpected status %d: %s" operation_id status body
  | Invalid_response { operation_id; message } ->
      Format.fprintf formatter "%s: invalid response: %s" operation_id message

type t = {
  transport : transport;
  base_url : string;
  auth : unit -> string option;
  headers : (string * string) list;
  operations : (string, Api_contract.operation) Hashtbl.t;
}

let strip_trailing_slashes url =
  let length = ref (String.length url) in
  while !length > 0 && url.[!length - 1] = '/' do
    decr length
  done;
  String.sub url 0 !length

let make ?(auth = fun () -> None) ?(headers = []) ~transport ~base_url ~operations () =
  let table = Hashtbl.create (List.length operations) in
  List.iter
    (fun (operation : Api_contract.operation) ->
      if Hashtbl.mem table operation.operation_id then
        invalid_arg
          (Printf.sprintf "Api_client.make: duplicate operation id %S"
             operation.operation_id);
      Hashtbl.add table operation.operation_id operation)
    operations;
  {
    transport;
    base_url = strip_trailing_slashes base_url;
    auth;
    headers;
    operations = table;
  }

let method_string : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let normalize_header name = String.lowercase_ascii name

let has_header name headers =
  List.exists
    (fun (key, _) -> String.equal (normalize_header key) (normalize_header name))
    headers

let set_header name value headers =
  (name, value)
  :: List.filter
       (fun (key, _) ->
         not (String.equal (normalize_header key) (normalize_header name)))
       headers

(* A path parameter is one ['/'-separated] segment of the operation's Dream-style
   path, ["/api/entries/:id"], so substitution is segment by segment and needs no
   escaping of the surrounding slashes. *)
let build_path (operation : Api_contract.operation) path =
  let rec loop acc = function
    | [] -> Ok (List.rev acc)
    | segment :: rest ->
        let length = String.length segment in
        if length > 0 && segment.[0] = ':' then
          let name = String.sub segment 1 (length - 1) in
          match List.assoc_opt name path with
          | Some value -> loop (Uri.pct_encode ~component:`Path value :: acc) rest
          | None ->
              Error
                (Missing_parameter
                   { operation_id = operation.operation_id; name; location = "path" })
        else loop (segment :: acc) rest
  in
  match loop [] (String.split_on_char '/' operation.path) with
  | Ok segments -> Ok (String.concat "/" segments)
  | Error _ as error -> error

let build_query query =
  query
  |> List.map (fun (name, value) ->
      Uri.pct_encode ~component:`Query_key name
      ^ "="
      ^ Uri.pct_encode ~component:`Query_value value)
  |> String.concat "&"

(* The contract knows which parameters are required. A generated client always supplies
   them, so this only fires for hand-written calls; failing before the request is sent
   keeps a missing parameter from becoming a confusing 4xx. *)
let first_missing (operation : Api_contract.operation) ~path ~query ~headers =
  let supplied location =
    match location with
    | `Path -> List.map fst path
    | `Query -> List.map fst query
    | `Header -> List.map fst headers
  in
  List.find_opt
    (fun (parameter : Api_contract.parameter) ->
      parameter.required && not (List.mem parameter.name (supplied parameter.location)))
    operation.parameters

let traceparent_headers () =
  match App_telemetry.current_trace () with
  | Some (trace_id, span_id) ->
      [ ("traceparent", App_telemetry.traceparent ~trace_id ~parent_span_id:span_id) ]
  | None -> []

let request_headers client (operation : Api_contract.operation) call_headers body =
  let headers = client.headers @ call_headers in
  let headers =
    if has_header "traceparent" headers then headers
    else traceparent_headers () @ headers
  in
  let headers =
    match operation.security with
    | Api_contract.No_security -> headers
    | Required_token scheme | Optional_token scheme -> (
        match client.auth () with
        | Some token ->
            set_header "Authorization" (scheme.header_scheme ^ " " ^ token) headers
        | None -> headers)
  in
  match body with
  | Some _ when not (has_header "Content-Type" headers) ->
      set_header "Content-Type" "application/json" headers
  | _ -> headers

let documented_response (operation : Api_contract.operation) status =
  List.find_opt
    (fun (response : Api_contract.response) ->
      match int_of_string_opt response.status with
      | Some documented -> documented = status
      | None -> false)
    operation.responses

(* Returns the operation and the raw response so the JSON and unit wrappers can share
   one interpretation path. *)
let perform client ~operation_id ~path ~query ~headers ~body =
  match Hashtbl.find_opt client.operations operation_id with
  | None -> Lwt.return (Error (Unknown_operation { operation_id }))
  | Some operation -> (
      match
        first_missing operation ~path ~query ~headers:(client.headers @ headers)
      with
      | Some (parameter : Api_contract.parameter) ->
          Lwt.return
            (Error
               (Missing_parameter
                  {
                    operation_id;
                    name = parameter.name;
                    location = location_name parameter.location;
                  }))
      | None -> (
          match build_path operation path with
          | Error _ as error -> Lwt.return error
          | Ok path_string -> (
              let query_string = build_query query in
              let url =
                client.base_url ^ path_string
                ^ if String.equal query_string "" then "" else "?" ^ query_string
              in
              let request =
                {
                  method_ = method_string operation.meth;
                  url;
                  headers = request_headers client operation headers body;
                  body = Option.map Yojson.Safe.to_string body;
                }
              in
              let open Lwt.Syntax in
              let* result = client.transport request in
              match result with
              | Error diagnostic ->
                  Lwt.return (Error (Transport { operation_id; diagnostic }))
              | Ok response -> Lwt.return (Ok (operation, response)))))

let interpret (operation : Api_contract.operation) response =
  if response.status < 200 || response.status >= 300 then
    Lwt.return
      (Error
         (Unexpected_status
            {
              operation_id = operation.operation_id;
              status = response.status;
              body = response.body;
            }))
  else
    match documented_response operation response.status with
    | Some { schema = Some _; _ } -> (
        if String.trim response.body = "" then
          Lwt.return
            (Error
               (Invalid_response
                  {
                    operation_id = operation.operation_id;
                    message = "expected a JSON response body";
                  }))
        else
          match Yojson.Safe.from_string response.body with
          | json -> Lwt.return (Ok (Some json))
          | exception Yojson.Json_error message ->
              Lwt.return
                (Error
                   (Invalid_response { operation_id = operation.operation_id; message }))
        )
    | _ -> Lwt.return (Ok None)

(* One client span per call, reported to whatever telemetry the enclosing request
   installed. The runtime has no request of its own, so it reads the ambient telemetry
   through [App_telemetry.current]. *)
(* One client span per call, reported to whatever telemetry the enclosing request
   installed. The runtime has no request of its own, so it reads the ambient telemetry
   through [App_telemetry.current]. *)
let call ?(path = []) ?(query = []) ?(headers = []) ?body ~operation_id client =
  let span =
    App_telemetry.start ~kind:App_telemetry.Client ~name:("client " ^ operation_id)
      ~attributes:[ ("operation.id", operation_id) ]
  in
  (* The client span is installed for the exchange so the outgoing request can carry a
     [traceparent] naming it as the parent, and a downstream service continues the same
     trace. *)
  App_telemetry.with_span span (fun () ->
      let open Lwt.Syntax in
      let* result = perform client ~operation_id ~path ~query ~headers ~body in
      (match result with
      | Error _ -> App_telemetry.finish span (`Error "transport")
      | Ok (_operation, response) ->
          let outcome =
            if response.status >= 200 && response.status < 300 then `Ok
            else `Error (string_of_int response.status)
          in
          (* The status is only known now, so it is added to the started span. *)
          App_telemetry.finish
            {
              span with
              attributes =
                span.attributes
                @ [ ("http.response.status_code", string_of_int response.status) ];
            }
            outcome);
      match result with
      | Error _ as error -> Lwt.return error
      | Ok (operation, response) -> interpret operation response)

let call_json ?(path = []) ?(query = []) ?(headers = []) ?body ~operation_id client =
  let open Lwt.Syntax in
  let* result = call ~path ~query ~headers ?body ~operation_id client in
  match result with
  | Ok (Some json) -> Lwt.return (Ok json)
  | Ok None ->
      Lwt.return
        (Error
           (Invalid_response { operation_id; message = "expected a JSON response body" }))
  | Error _ as error -> Lwt.return error

let json_decoder value = Ok value

let call_decode ?(path = []) ?(query = []) ?(headers = []) ?body ~operation_id ~decode
    client =
  let open Lwt.Syntax in
  let* result = call ~path ~query ~headers ?body ~operation_id client in
  match result with
  | Ok (Some json) -> (
      match decode json with
      | Ok value -> Lwt.return (Ok value)
      | Error message -> Lwt.return (Error (Invalid_response { operation_id; message }))
      )
  | Ok None ->
      Lwt.return
        (Error
           (Invalid_response { operation_id; message = "expected a JSON response body" }))
  | Error _ as error -> Lwt.return error

let call_unit ?(path = []) ?(query = []) ?(headers = []) ?body ~operation_id client =
  call ~path ~query ~headers ?body ~operation_id client
  |> Lwt.map (Result.map (fun _ -> ()))

let method_of_string = function
  | "GET" -> `GET
  | "POST" -> `POST
  | "PUT" -> `PUT
  | "PATCH" -> `PATCH
  | "DELETE" -> `DELETE
  | method_ -> invalid_arg (Printf.sprintf "Api_client: unknown method %S" method_)

let dream_transport handler request =
  let uri = Uri.of_string request.url in
  let target = match Uri.path_and_query uri with "" -> "/" | target -> target in
  let headers =
    if has_header "Host" request.headers then request.headers
    else ("Host", Uri.host_with_default uri) :: request.headers
  in
  let dream_request =
    Dream.request
      ~method_:(method_of_string request.method_)
      ~target ~headers
      (Option.value request.body ~default:"")
  in
  let open Lwt.Syntax in
  let* response = handler dream_request in
  let status = Dream.status response |> Dream.status_to_int in
  let headers = Dream.all_headers response in
  let+ body = Dream.body response in
  Ok { status; headers; body }
