let openapi_path path =
  path |> String.split_on_char '/'
  |> List.map (fun segment ->
      if String.length segment > 0 && segment.[0] = ':' then
        Printf.sprintf "{%s}" (String.sub segment 1 (String.length segment - 1))
      else segment)
  |> String.concat "/"

let method_name : Api_contract.http_method -> string = function
  | `GET -> "get"
  | `POST -> "post"
  | `PUT -> "put"
  | `PATCH -> "patch"
  | `DELETE -> "delete"

let location_name : Api_contract.parameter_location -> string = function
  | `Path -> "path"
  | `Query -> "query"
  | `Header -> "header"

let parameter_json (parameter : Api_contract.parameter) =
  `Assoc
    ([
       ("name", `String parameter.name);
       ("in", `String (location_name parameter.location));
       ("required", `Bool parameter.required);
       ("schema", parameter.schema);
     ]
    @
    match parameter.description with
    | None -> []
    | Some value -> [ ("description", `String value) ])

let header_json (header : Api_contract.response_header) =
  `Assoc
    ((match header.header_description with
       | None -> []
       | Some description -> [ ("description", `String description) ])
    @ [ ("schema", header.header_schema) ])

(* One entry per media type, each with the same schema. A JSON body therefore renders
   exactly as it did before media types were recorded. *)
let content_json media_types schema =
  `Assoc
    (List.map
       (fun media_type -> (media_type, `Assoc [ ("schema", schema) ]))
       media_types)

let response_json (response : Api_contract.response) =
  let content =
    match response.schema with
    | None -> []
    | Some schema -> [ ("content", content_json response.media_types schema) ]
  in
  let headers =
    match response.headers with
    | [] -> []
    | headers ->
        [
          ( "headers",
            `Assoc
              (List.map
                 (fun (header : Api_contract.response_header) ->
                   (header.header_name, header_json header))
                 headers) );
        ]
  in
  ( response.status,
    `Assoc ((("description", `String response.description) :: headers) @ content) )

let security_json : Api_contract.security -> (string * Yojson.Safe.t) list = function
  | No_security -> []
  | Required_token scheme ->
      [ ("security", `List [ `Assoc [ (scheme.scheme_name, `List []) ] ]) ]
  | Optional_token scheme ->
      [ ("security", `List [ `Assoc [ (scheme.scheme_name, `List []) ]; `Assoc [] ]) ]

(* Every scheme an endpoint refers to, once each, in name order. Two schemes with one
   name but different definitions would document one of them silently, so they are
   rejected. *)
let security_schemes (endpoints : Api_contract.operation list) =
  let add schemes (scheme : Api_contract.security_scheme) =
    match List.assoc_opt scheme.scheme_name schemes with
    | None -> (scheme.scheme_name, scheme) :: schemes
    | Some existing when existing = scheme -> schemes
    | Some _ ->
        invalid_arg
          (Printf.sprintf "security scheme %S has two different definitions"
             scheme.scheme_name)
  in
  List.fold_left
    (fun schemes (endpoint : Api_contract.operation) ->
      match endpoint.security with
      | No_security -> schemes
      | Required_token scheme | Optional_token scheme -> add schemes scheme)
    [] endpoints
  |> List.sort (fun (left, _) (right, _) -> String.compare left right)
  |> List.map (fun (name, (scheme : Api_contract.security_scheme)) ->
      let definition =
        match scheme.scheme_kind with
        | Api_contract.Http_bearer ->
            `Assoc
              [
                ("type", `String "http");
                ("scheme", `String "bearer");
                ("description", `String scheme.description);
              ]
        | Api_contract.Header_token ->
            `Assoc
              [
                ("type", `String "apiKey");
                ("in", `String "header");
                ("name", `String "Authorization");
                ("description", `String scheme.description);
              ]
        | Api_contract.Cookie_token cookie ->
            `Assoc
              [
                ("type", `String "apiKey");
                ("in", `String "cookie");
                ("name", `String cookie);
                ("description", `String scheme.description);
              ]
      in
      (name, definition))

let operation_json (endpoint : Api_contract.operation) =
  let request_body =
    match endpoint.request_body with
    | None -> []
    | Some body ->
        [
          ( "requestBody",
            `Assoc
              [
                ("required", `Bool body.required);
                ("content", content_json body.media_types body.schema);
              ] );
        ]
  in
  let description =
    match endpoint.description with
    | None -> []
    | Some description -> [ ("description", `String description) ]
  in
  let deprecated = if endpoint.deprecated then [ ("deprecated", `Bool true) ] else [] in
  `Assoc
    ([
       ("tags", `List (List.map (fun tag -> `String tag) endpoint.tags));
       ("summary", `String endpoint.summary);
       ("operationId", `String endpoint.operation_id);
       ("parameters", `List (List.map parameter_json endpoint.parameters));
       ("responses", `Assoc (List.map response_json endpoint.responses));
     ]
    @ description @ deprecated @ request_body
    @ security_json endpoint.security)

let paths_json endpoints =
  let add (endpoint : Api_contract.operation) paths =
    let path = openapi_path endpoint.path in
    let operation = (method_name endpoint.meth, operation_json endpoint) in
    let existing = Option.value ~default:[] (List.assoc_opt path paths) in
    (path, operation :: existing) :: List.remove_assoc path paths
  in
  List.fold_right add endpoints []
  |> List.map (fun (path, operations) -> (path, `Assoc operations))

let componentize endpoints =
  let components = Hashtbl.create 32 in
  let rec schema = function
    | `Assoc fields -> (
        let component =
          match List.assoc_opt "x-component-name" fields with
          | Some (`String name) -> Some name
          | _ -> None
        in
        let value =
          fields
          |> List.remove_assoc "x-component-name"
          |> List.map (fun (name, value) -> (name, schema value))
          |> fun fields -> `Assoc fields
        in
        match component with
        | None -> value
        | Some name ->
            (match Hashtbl.find_opt components name with
            | None -> Hashtbl.add components name value
            | Some existing when existing = value -> ()
            | Some _ -> invalid_arg ("conflicting OpenAPI component schema: " ^ name));
            `Assoc [ ("$ref", `String ("#/components/schemas/" ^ name)) ])
    | `List values -> `List (List.map schema values)
    | value -> value
  in
  let endpoint (endpoint : Api_contract.operation) =
    {
      endpoint with
      parameters =
        List.map
          (fun (parameter : Api_contract.parameter) ->
            { parameter with schema = schema parameter.schema })
          endpoint.parameters;
      request_body =
        Option.map
          (fun (body : Api_contract.request_body) ->
            { body with schema = schema body.schema })
          endpoint.request_body;
      responses =
        List.map
          (fun (response : Api_contract.response) ->
            {
              response with
              schema = Option.map schema response.schema;
              headers =
                List.map
                  (fun (header : Api_contract.response_header) ->
                    { header with header_schema = schema header.header_schema })
                  response.headers;
            })
          endpoint.responses;
    }
  in
  let endpoints = List.map endpoint endpoints in
  let schemas =
    Hashtbl.to_seq components |> List.of_seq
    |> List.sort (fun (left, _) (right, _) -> String.compare left right)
  in
  (endpoints, schemas)

let json ?(title = "API") ?(version = "1.0.0") ?(servers = []) endpoints =
  let endpoints, schemas = componentize endpoints in
  `Assoc
    [
      ("openapi", `String "3.1.1");
      ("info", `Assoc [ ("title", `String title); ("version", `String version) ]);
      ("servers", `List (List.map (fun url -> `Assoc [ ("url", `String url) ]) servers));
      ("paths", `Assoc (paths_json endpoints));
      ( "components",
        `Assoc
          [
            ("securitySchemes", `Assoc (security_schemes endpoints));
            ("schemas", `Assoc schemas);
          ] );
    ]
