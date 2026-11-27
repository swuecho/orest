(* Contract conformance for tests. See the .mli for the contract. *)

type direction = [ `Request | `Response ]

type failure = {
  operation_id : string;
  direction : direction;
  errors : Json_schema.error list;
}

let pp_failure formatter { operation_id; direction; errors } =
  Format.fprintf formatter "%s %s: %a" operation_id
    (match direction with `Request -> "request" | `Response -> "response")
    (Format.pp_print_list
       ~pp_sep:(fun formatter () -> Format.fprintf formatter "; ")
       Json_schema.pp_error)
    errors

let split_path path =
  String.split_on_char '/' path |> List.filter (fun segment -> segment <> "")

let strip_query target =
  match String.index_opt target '?' with
  | Some index -> String.sub target 0 index
  | None -> target

let is_parameter segment =
  String.length segment > 0 && (segment.[0] = ':' || segment.[0] = '{')

let path_matches template target =
  let template_segments = split_path template in
  let target_segments = split_path (strip_query target) in
  List.length template_segments = List.length target_segments
  && List.for_all2
       (fun template target -> is_parameter template || String.equal template target)
       template_segments target_segments

let method_matches (contract : Api_contract.http_method) (request : Dream.method_) =
  match (contract, request) with
  | `GET, `GET | `POST, `POST | `PUT, `PUT | `PATCH, `PATCH | `DELETE, `DELETE -> true
  | _ -> false

let find_operation operations ~method_ ~target =
  List.find_opt
    (fun (operation : Api_contract.operation) ->
      method_matches operation.meth method_ && path_matches operation.path target)
    operations

(* Only a JSON body can be validated against a JSON Schema; an HTML page or a form
   documented with a string schema is not checked. *)
let is_json media_types = List.mem "application/json" media_types

let find_response (operation : Api_contract.operation) status =
  let status_code = string_of_int status in
  List.find_opt
    (fun (response : Api_contract.response) -> String.equal response.status status_code)
    operation.responses

let has_default_response (operation : Api_contract.operation) =
  List.exists
    (fun (response : Api_contract.response) -> String.equal response.status "default")
    operation.responses

(* Server-level middleware responses that apply across operations rather than belonging
   to any individual operation's error catalogue: conditional-GET 304 from [Http_cache]
   and 429 from [Rate_limit]. *)
let is_server_level_status (operation : Api_contract.operation) status =
  status = 429 || (status = 304 && operation.meth = `GET)

let violation ~operation_id ~direction message =
  [ { operation_id; direction; errors = [ { Json_schema.path = "$"; message } ] } ]

let validate_json schema ~operation_id ~direction body =
  match Yojson.Safe.from_string body with
  | exception _ -> violation ~operation_id ~direction "is not valid JSON"
  | value -> (
      match Json_schema.validate ~schema value with
      | Ok () -> []
      | Error errors -> [ { operation_id; direction; errors } ])

let check_request operations ~method_ ~target ~json =
  match json with
  | None -> []
  | Some body -> (
      match find_operation operations ~method_ ~target with
      | None -> []
      | Some operation -> (
          match operation.request_body with
          | Some request_body when is_json request_body.media_types ->
              validate_json request_body.schema ~operation_id:operation.operation_id
                ~direction:`Request body
          | Some _ | None -> []))

let check_response operations ~method_ ~target ~status ~body =
  match find_operation operations ~method_ ~target with
  | None -> []
  | Some operation -> (
      match find_response operation status with
      | None ->
          if has_default_response operation || is_server_level_status operation status
          then []
          else
            violation ~operation_id:operation.operation_id ~direction:`Response
              (Printf.sprintf "status %d is not documented" status)
      | Some response when not (is_json response.media_types) -> []
      | Some response -> (
          match response.schema with
          | None -> []
          | Some schema ->
              if String.trim body = "" then
                violation ~operation_id:operation.operation_id ~direction:`Response
                  "has no body for a documented JSON response"
              else
                validate_json schema ~operation_id:operation.operation_id
                  ~direction:`Response body))

let send handler operations ?token_scheme ?token ?json ?headers ?method_ target =
  let method_ = Option.value method_ ~default:`GET in
  let reply =
    Http_harness.send handler ?token_scheme ?token ?json ?headers ~method_ target
  in
  let failures =
    check_response operations ~method_ ~target ~status:reply.status ~body:reply.body
  in
  (match failures with
  | [] -> ()
  | failures ->
      failwith
        (Printf.sprintf "contract conformance:\n%s"
           (String.concat "\n" (List.map (Format.asprintf "%a" pp_failure) failures))));
  reply

let fail_on = function
  | [] -> ()
  | failures ->
      failwith
        (Printf.sprintf "contract conformance:\n%s"
           (String.concat "\n" (List.map (Format.asprintf "%a" pp_failure) failures)))

(* A client's exchange checked like [send]'s: the request body before it is sent, and
   the response body after it arrives. *)
let transport operations inner (request : Api_client.request) =
  let open Lwt.Syntax in
  let method_ = Dream.string_to_method request.method_ in
  let target =
    match Uri.path_and_query (Uri.of_string request.url) with
    | "" -> "/"
    | target -> target
  in
  fail_on (check_request operations ~method_ ~target ~json:request.body);
  let+ response = inner request in
  (match response with
  | Ok (response : Api_client.response) ->
      fail_on
        (check_response operations ~method_ ~target ~status:response.status
           ~body:response.body)
  | Error _ -> ());
  response
