(* Contract comparison. Only what a client observes is compared: the method, path,
   parameters, request body, response statuses and schemas, and the security shape.
   Documentation fields are deliberately ignored so a wording change is not reported as a
   contract change. *)

open Api_contract

type severity = Breaking | Compatible
type change = { severity : severity; operation_id : string; description : string }

let is_breaking change = change.severity = Breaking

let pp_change formatter { severity; operation_id; description } =
  Format.fprintf formatter "%s %s: %s"
    (match severity with Breaking -> "breaking" | Compatible -> "compatible")
    operation_id description

let location_name : Api_contract.parameter_location -> string = function
  | `Path -> "path"
  | `Query -> "query"
  | `Header -> "header"

let parameter_key (parameter : Api_contract.parameter) =
  (parameter.name, parameter.location)

(* A [default] response is the one a handler builds whole (Response.http): it is the
   operation's answer, so it is compared like a [2xx]. *)
let status_is_success status =
  match int_of_string_opt status with
  | Some status -> status >= 200 && status < 300
  | None -> String.equal status "default"

(* Media types a client must handle that it did not before, or may no longer use. *)
let missing ~from within =
  List.filter (fun media_type -> not (List.mem media_type within)) from

(* [x-brand] and [x-component-name] annotate a scalar for the generated client. They
   change the generated types but not what a client sends or receives, so they are
   stripped before a schema is compared or digested. Otherwise adding a brand would read
   as a breaking change and churn every baseline digest. *)
let is_annotation name =
  String.equal name "x-brand" || String.equal name "x-component-name"

let rec normalize_schema = function
  | `Assoc fields ->
      `Assoc
        (fields
        |> List.filter (fun (name, _) -> not (is_annotation name))
        |> List.map (fun (name, value) -> (name, normalize_schema value)))
  | `List values -> `List (List.map normalize_schema values)
  | value -> value

let schema_changed old current = normalize_schema old <> normalize_schema current

(* Canonical JSON for digesting: object keys are sorted, so a reordering a client cannot
   observe — a record field emitted in a different order, for example — does not change
   the digest. Array order is preserved, because [enum] and [required] order is part of
   the document even where it is not part of validation. *)
let rec canonical = function
  | `Assoc fields ->
      `Assoc
        (fields
        |> List.map (fun (name, value) -> (name, canonical value))
        |> List.sort (fun (left, _) (right, _) -> String.compare left right))
  | `List values -> `List (List.map canonical values)
  | value -> value

(* Parameters are identified by (name, location), so moving one reads as a removal plus
   an addition; the addition is breaking when the new parameter is required. *)
let diff_parameters ~operation_id old current =
  let changes = ref [] in
  let add severity description =
    changes := { severity; operation_id; description } :: !changes
  in
  List.iter
    (fun (parameter : Api_contract.parameter) ->
      match
        List.find_opt
          (fun (candidate : Api_contract.parameter) ->
            parameter_key candidate = parameter_key parameter)
          current
      with
      | None ->
          add Compatible
            (Printf.sprintf "removed %s parameter %S"
               (location_name parameter.location)
               parameter.name)
      | Some updated ->
          let name =
            Printf.sprintf "%s parameter %S"
              (location_name parameter.location)
              parameter.name
          in
          if (not parameter.required) && updated.required then
            add Breaking (name ^ " is now required")
          else if parameter.required && not updated.required then
            add Compatible (name ^ " is now optional")
          else if schema_changed parameter.schema updated.schema then
            add Breaking (name ^ " changed schema"))
    old;
  List.iter
    (fun (parameter : Api_contract.parameter) ->
      if
        not
          (List.exists
             (fun (candidate : Api_contract.parameter) ->
               parameter_key candidate = parameter_key parameter)
             old)
      then
        add
          (if parameter.required then Breaking else Compatible)
          (Printf.sprintf "added %s parameter %S"
             (location_name parameter.location)
             parameter.name))
    current;
  List.rev !changes

let diff_body ~operation_id old current =
  let change severity description = [ { severity; operation_id; description } ] in
  match (old, current) with
  | None, None -> []
  | None, Some (body : Api_contract.request_body) ->
      change (if body.required then Breaking else Compatible) "added a request body"
  | Some _, None -> change Compatible "removed the request body"
  | ( Some (old_body : Api_contract.request_body),
      Some (new_body : Api_contract.request_body) ) ->
      (if (not old_body.required) && new_body.required then
         change Breaking "request body is now required"
       else [])
      @ (if schema_changed old_body.schema new_body.schema then
           change Breaking "request body changed schema"
         else [])
      @ List.map
          (fun media_type ->
            {
              severity = Breaking;
              operation_id;
              description =
                Printf.sprintf "request body no longer accepts %s" media_type;
            })
          (missing ~from:old_body.media_types new_body.media_types)
      @ List.map
          (fun media_type ->
            {
              severity = Compatible;
              operation_id;
              description = Printf.sprintf "request body now accepts %s" media_type;
            })
          (missing ~from:new_body.media_types old_body.media_types)

(* A success response that may now arrive in a media type the client never received
   is breaking; one that no longer uses a media type is not. *)
let diff_responses ~operation_id old current =
  List.concat_map
    (fun (response : Api_contract.response) ->
      match
        List.find_opt
          (fun (candidate : Api_contract.response) ->
            candidate.status = response.status)
          current
      with
      | None ->
          [
            {
              severity =
                (if status_is_success response.status then Breaking else Compatible);
              operation_id;
              description = Printf.sprintf "removed response %s" response.status;
            };
          ]
      | Some updated ->
          if not (status_is_success response.status) then []
          else
            (if
               Option.map normalize_schema response.schema
               <> Option.map normalize_schema updated.schema
             then
               [
                 {
                   severity = Breaking;
                   operation_id;
                   description =
                     Printf.sprintf "response %s changed schema" response.status;
                 };
               ]
             else [])
            @
            if Option.is_none response.schema || Option.is_none updated.schema then []
            else
              List.map
                (fun media_type ->
                  {
                    severity = Breaking;
                    operation_id;
                    description =
                      Printf.sprintf "response %s may now be %s" response.status
                        media_type;
                  })
                (missing ~from:updated.media_types response.media_types))
    old

let diff_security ~operation_id old current =
  match (old, current) with
  | Api_contract.No_security, Required_token _ ->
      [
        {
          severity = Breaking;
          operation_id;
          description = "authentication is now required";
        };
      ]
  | No_security, Optional_token _ ->
      [
        {
          severity = Compatible;
          operation_id;
          description = "authentication is now accepted";
        };
      ]
  | Required_token _, No_security ->
      [
        {
          severity = Compatible;
          operation_id;
          description = "authentication is no longer required";
        };
      ]
  | Optional_token _, No_security ->
      [
        {
          severity = Compatible;
          operation_id;
          description = "authentication is no longer accepted";
        };
      ]
  | Required_token old_scheme, Required_token new_scheme
  | Optional_token old_scheme, Optional_token new_scheme
    when old_scheme <> new_scheme ->
      [
        {
          severity = Breaking;
          operation_id;
          description =
            Printf.sprintf "security scheme changed from %S to %S"
              old_scheme.scheme_name new_scheme.scheme_name;
        };
      ]
  | _ -> []

let diff_operation (old : Api_contract.operation) (current : Api_contract.operation) =
  let operation_id = current.operation_id in
  let change severity description = { severity; operation_id; description } in
  (if old.meth <> current.meth then [ change Breaking "changed HTTP method" ] else [])
  @ (if old.path <> current.path then [ change Breaking "changed path" ] else [])
  @ diff_parameters ~operation_id old.parameters current.parameters
  @ diff_body ~operation_id old.request_body current.request_body
  @ diff_responses ~operation_id old.responses current.responses
  @ diff_security ~operation_id old.security current.security

let diff ~old ~current =
  let changes = ref [] in
  List.iter
    (fun (previous : Api_contract.operation) ->
      match
        List.find_opt
          (fun (candidate : Api_contract.operation) ->
            candidate.operation_id = previous.operation_id)
          current
      with
      | None ->
          changes :=
            {
              severity = Breaking;
              operation_id = previous.operation_id;
              description = "removed operation";
            }
            :: !changes
      | Some updated -> changes := diff_operation previous updated @ !changes)
    old;
  List.iter
    (fun (added : Api_contract.operation) ->
      if
        not
          (List.exists
             (fun (previous : Api_contract.operation) ->
               previous.operation_id = added.operation_id)
             old)
      then
        changes :=
          {
            severity = Compatible;
            operation_id = added.operation_id;
            description = "added operation";
          }
          :: !changes)
    current;
  List.rev !changes
  |> List.sort (fun left right ->
      match String.compare left.operation_id right.operation_id with
      | 0 -> String.compare left.description right.description
      | order -> order)

(* A JSON snapshot of the client-visible contract. Fields the diff ignores are not
   written and take placeholder values when read, which keeps a committed baseline small
   and stable. *)

module Snapshot = struct
  let ( let* ) = Result.bind

  let parse to_result json =
    try Ok (to_result json) with
    | Yojson.Safe.Util.Type_error (message, _) -> Error message
    | Not_found -> Error "missing field"

  let string json = parse Yojson.Safe.Util.to_string json
  let bool json = parse Yojson.Safe.Util.to_bool json
  let list json = parse Yojson.Safe.Util.to_list json

  let member name json =
    let fields = parse Yojson.Safe.Util.to_assoc json in
    let* fields = fields in
    match List.assoc_opt name fields with
    | Some value -> Ok value
    | None -> Error ("missing field " ^ name)

  let optional name json =
    match member name json with
    | Ok `Null | Error _ -> Ok None
    | Ok value -> Ok (Some value)

  let location_to_string : Api_contract.parameter_location -> string = function
    | `Path -> "path"
    | `Query -> "query"
    | `Header -> "header"

  let location_of_string = function
    | "path" -> Ok `Path
    | "query" -> Ok `Query
    | "header" -> Ok `Header
    | other -> Error ("unknown parameter location " ^ other)

  let scheme_kind_to_string : Api_contract.scheme_kind -> string = function
    | Header_token -> "header_token"
    | Http_bearer -> "http_bearer"
    | Cookie_token _ -> "cookie_token"

  (* A cookie scheme also records its cookie name; the two token kinds have none. *)
  let scheme_kind_fields : Api_contract.scheme_kind -> (string * Yojson.Safe.t) list =
    function
    | Header_token | Http_bearer -> []
    | Cookie_token cookie -> [ ("cookie", `String cookie) ]

  let scheme_kind_of_yojson kind json =
    match kind with
    | "header_token" -> Ok Api_contract.Header_token
    | "http_bearer" -> Ok Api_contract.Http_bearer
    | "cookie_token" ->
        let* cookie = member "cookie" json in
        let* cookie = string cookie in
        Ok (Api_contract.Cookie_token cookie)
    | other -> Error ("unknown security scheme kind " ^ other)

  (* JSON is the default media type and is not written, so a JSON-only contract's
     baseline is unchanged by media types being recorded. *)
  let media_types_to_yojson media_types =
    if media_types = Api_contract.json_media_types then []
    else [ ("mediaTypes", `List (List.map (fun media -> `String media) media_types)) ]

  let media_types_of_yojson json =
    let* media_types = optional "mediaTypes" json in
    match media_types with
    | None -> Ok Api_contract.json_media_types
    | Some media_types ->
        let* media_types = list media_types in
        List.fold_right
          (fun media_type acc ->
            let* acc = acc in
            let* media_type = string media_type in
            Ok (media_type :: acc))
          media_types (Ok [])

  let digest_schema schema =
    `String
      ("md5:"
      ^ Digest.to_hex
          (Digest.string (Yojson.Safe.to_string (canonical (normalize_schema schema))))
      )

  let parameter_to_yojson (parameter : Api_contract.parameter) =
    `Assoc
      [
        ("name", `String parameter.name);
        ("in", `String (location_to_string parameter.location));
        ("required", `Bool parameter.required);
        ("schema", digest_schema parameter.schema);
      ]

  let parameter_of_yojson json =
    let* name = member "name" json in
    let* name = string name in
    let* location = member "in" json in
    let* location = string location in
    let* location = location_of_string location in
    let* required = member "required" json in
    let* required = bool required in
    let* schema = member "schema" json in
    Ok
      ({ Api_contract.name; location; required; description = None; schema }
        : Api_contract.parameter)

  let request_body_to_yojson (body : Api_contract.request_body) =
    `Assoc
      ([ ("required", `Bool body.required); ("schema", digest_schema body.schema) ]
      @ media_types_to_yojson body.media_types)

  let request_body_of_yojson json =
    let* required = member "required" json in
    let* required = bool required in
    let* schema = member "schema" json in
    let* media_types = media_types_of_yojson json in
    Ok ({ Api_contract.required; schema; media_types } : Api_contract.request_body)

  (* Only a success response's schema is snapshotted: a changed error body does not
     change what an existing client must send, and the diff only reports removed
     non-success statuses. *)
  let response_to_yojson (response : Api_contract.response) =
    `Assoc
      ([ ("status", `String response.status) ]
      @
      match response.schema with
      | Some schema when status_is_success response.status ->
          ("schema", digest_schema schema) :: media_types_to_yojson response.media_types
      | _ -> [])

  let response_of_yojson json =
    let* status = member "status" json in
    let* status = string status in
    let* schema = optional "schema" json in
    let* media_types = media_types_of_yojson json in
    Ok
      ({ Api_contract.status; description = ""; schema; media_types; headers = [] }
        : Api_contract.response)

  let security_to_yojson = function
    | Api_contract.No_security -> `Assoc [ ("type", `String "none") ]
    | Required_token scheme ->
        `Assoc
          [
            ("type", `String "required");
            ( "scheme",
              `Assoc
                ([
                   ("name", `String scheme.scheme_name);
                   ("kind", `String (scheme_kind_to_string scheme.scheme_kind));
                 ]
                @ scheme_kind_fields scheme.scheme_kind
                @ [
                    ("header_scheme", `String scheme.header_scheme);
                    ("description", `String scheme.description);
                  ]) );
          ]
    | Optional_token scheme ->
        `Assoc
          [
            ("type", `String "optional");
            ( "scheme",
              `Assoc
                ([
                   ("name", `String scheme.scheme_name);
                   ("kind", `String (scheme_kind_to_string scheme.scheme_kind));
                 ]
                @ scheme_kind_fields scheme.scheme_kind
                @ [
                    ("header_scheme", `String scheme.header_scheme);
                    ("description", `String scheme.description);
                  ]) );
          ]

  let scheme_of_yojson json =
    let* name = member "name" json in
    let* name = string name in
    let* kind = member "kind" json in
    let* kind = string kind in
    let* kind = scheme_kind_of_yojson kind json in
    let* header_scheme = member "header_scheme" json in
    let* header_scheme = string header_scheme in
    let* description = member "description" json in
    let* description = string description in
    Ok
      ({
         Api_contract.scheme_name = name;
         scheme_kind = kind;
         header_scheme;
         description;
       }
        : Api_contract.security_scheme)

  let security_of_yojson json =
    let* kind = member "type" json in
    let* kind = string kind in
    match kind with
    | "none" -> Ok Api_contract.No_security
    | "required" ->
        let* scheme = member "scheme" json in
        let* scheme = scheme_of_yojson scheme in
        Ok (Api_contract.Required_token scheme)
    | "optional" ->
        let* scheme = member "scheme" json in
        let* scheme = scheme_of_yojson scheme in
        Ok (Api_contract.Optional_token scheme)
    | other -> Error ("unknown security type " ^ other)

  let method_to_string : Api_contract.http_method -> string = function
    | `GET -> "GET"
    | `POST -> "POST"
    | `PUT -> "PUT"
    | `PATCH -> "PATCH"
    | `DELETE -> "DELETE"

  let method_of_string = function
    | "GET" -> Ok `GET
    | "POST" -> Ok `POST
    | "PUT" -> Ok `PUT
    | "PATCH" -> Ok `PATCH
    | "DELETE" -> Ok `DELETE
    | other -> Error ("unknown method " ^ other)

  let operation_to_yojson (operation : Api_contract.operation) =
    `Assoc
      ([
         ("method", `String (method_to_string operation.meth));
         ("path", `String operation.path);
         ("operationId", `String operation.operation_id);
         ("parameters", `List (List.map parameter_to_yojson operation.parameters));
         ("responses", `List (List.map response_to_yojson operation.responses));
       ]
      @ (match operation.request_body with
        | Some body -> [ ("requestBody", request_body_to_yojson body) ]
        | None -> [])
      @ [ ("security", security_to_yojson operation.security) ])

  let traverse f items =
    List.fold_right
      (fun item acc ->
        let* acc = acc in
        let* item = f item in
        Ok (item :: acc))
      items (Ok [])

  let operation_of_yojson json =
    let* meth = member "method" json in
    let* meth = string meth in
    let* meth = method_of_string meth in
    let* path = member "path" json in
    let* path = string path in
    let* operation_id = member "operationId" json in
    let* operation_id = string operation_id in
    let* parameters = member "parameters" json in
    let* parameters = list parameters in
    let* parameters = traverse parameter_of_yojson parameters in
    let* responses = member "responses" json in
    let* responses = list responses in
    let* responses = traverse response_of_yojson responses in
    let* request_body = optional "requestBody" json in
    let* request_body =
      match request_body with
      | None -> Ok None
      | Some body -> request_body_of_yojson body |> Result.map Option.some
    in
    let* security = member "security" json in
    let* security = security_of_yojson security in
    Ok
      ({
         Api_contract.meth;
         path;
         tags = [];
         summary = "";
         summary_explicit = false;
         description = None;
         operation_id;
         deprecated = false;
         parameters;
         request_body;
         responses;
         security;
       }
        : Api_contract.operation)

  let to_yojson operations =
    `Assoc [ ("operations", `List (List.map operation_to_yojson operations)) ]

  (* Replace every schema with its digest, so a baseline stays small and is stable under
     schema wording that does not change the JSON. A live contract must be passed through
     this before it is compared with a baseline. *)
  let digest operations =
    List.map
      (fun (operation : Api_contract.operation) ->
        {
          operation with
          parameters =
            List.map
              (fun (parameter : Api_contract.parameter) ->
                { parameter with schema = digest_schema parameter.schema })
              operation.parameters;
          request_body =
            Option.map
              (fun (body : Api_contract.request_body) ->
                { body with schema = digest_schema body.schema })
              operation.request_body;
          responses =
            List.map
              (fun (response : Api_contract.response) ->
                {
                  response with
                  schema =
                    (if status_is_success response.status then
                       Option.map digest_schema response.schema
                     else None);
                })
              operation.responses;
        })
      operations

  let of_yojson json =
    let* operations = member "operations" json in
    let* operations = list operations in
    traverse operation_of_yojson operations
end
