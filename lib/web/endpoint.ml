type http_method = [ `GET | `POST | `PUT | `PATCH | `DELETE ]
type parameter_location = [ `Path | `Query | `Header ]

type parameter = {
  name : string;
  location : parameter_location;
  required : bool;
  description : string option;
  schema : Yojson.Safe.t;
}

type response = {
  status : string;
  description : string;
  schema : Yojson.Safe.t option;
}

type security = No_security | Required_token | Optional_token

type ('raw, 'validated) json_body = {
  decode : Yojson.Safe.t -> ('raw, string) result;
  validate : 'raw -> 'validated Validation.t;
  body_schema : Yojson.Safe.t;
}

type 'a json_response = {
  encode : 'a -> Yojson.Safe.t;
  response_schema : Yojson.Safe.t;
  response_status : Dream.status;
  response_description : string;
}

type t = {
  meth : http_method;
  path : string;
  tags : string list;
  summary : string;
  operation_id : string;
  parameters : parameter list;
  request_schema : Yojson.Safe.t option;
  responses : response list;
  security : security;
  handler : Dream.handler;
}

let string_schema = `Assoc [ ("type", `String "string") ]
let integer_schema = `Assoc [ ("type", `String "integer") ]

let parameter ?description ?(required = false) ~location ~name schema =
  { name; location; required; description; schema }

let response ?schema ~status ~description () = { status; description; schema }

let standard_error_responses =
  [
    response ~status:"401" ~description:"Authentication failed"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"403" ~description:"Operation is forbidden"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"404" ~description:"Resource was not found"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"409" ~description:"Resource already exists"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"422" ~description:"Request validation failed"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"500" ~description:"Internal server error"
      ~schema:Realworld_error_dto.response_openapi_schema ();
  ]

let json_body ~schema decode =
  { decode; validate = Validation.valid; body_schema = schema }

let validated_json_body ~schema ~validate decode =
  { decode; validate; body_schema = schema }

let json_response ?(status = `OK) ~description ~schema encode =
  {
    encode;
    response_schema = schema;
    response_status = status;
    response_description = description;
  }

let documented_json_response json =
  response
    ~status:(string_of_int (Dream.status_to_int json.response_status))
    ~description:json.response_description ~schema:json.response_schema ()

let make ?(tags = []) ?(parameters = []) ?request_schema
    ?(responses =
      [ response ~status:"200" ~description:"Successful response" () ])
    ?(security = No_security) ~meth ~operation_id ~summary path handler =
  {
    meth;
    path;
    tags;
    summary;
    operation_id;
    parameters;
    request_schema;
    responses;
    security;
    handler;
  }

let get = make ~meth:`GET
let post = make ~meth:`POST
let put = make ~meth:`PUT
let patch = make ~meth:`PATCH
let delete = make ~meth:`DELETE

let post_with_body ?tags ?parameters ?security ~summary ~operation_id ~body
    ~responses path handler =
  post ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema ~responses path handler

let put_with_body ?tags ?parameters ?security ~summary ~operation_id ~body
    ~responses path handler =
  put ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema ~responses path handler

let respond_json ?(respond_error = Http.respond_error) response request
    operation =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok value ->
      Http.json ~status:response.response_status (response.encode value)
  | Error error -> respond_error request error

let get_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json ?respond_error response request operation
  in
  get ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let post_result_json ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json ?respond_error response request operation
  in
  post ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let delete_json ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json ?respond_error response request operation
  in
  delete ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let with_json_body ?(respond_error = Http.respond_error) body response operation
    request =
  let open Lwt.Syntax in
  let* decoded = Http.decode_body body.decode request in
  match decoded with
  | Error error -> respond_error request error
  | Ok raw -> (
      match body.validate raw with
      | Error errors -> respond_error request (App_error.Invalid_input errors)
      | Ok validated ->
          respond_json ~respond_error response request (operation validated))

let post_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error body response operation request
  in
  post ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:(documented_json_response response :: error_responses)
    path handler

let put_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error body response operation request
  in
  put ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:(documented_json_response response :: error_responses)
    path handler

let patch_json ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error body response operation request
  in
  patch ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:(documented_json_response response :: error_responses)
    path handler

let no_content_handler ?(respond_error = Http.respond_error) operation request =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok () -> Dream.empty `No_Content
  | Error error -> respond_error request error

let delete_no_content ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~summary ~operation_id path operation =
  delete ?tags ?parameters ?security ~summary ~operation_id
    ~responses:
      (response ~status:"204" ~description:"No content" () :: error_responses)
    path
    (no_content_handler ?respond_error operation)

let dream_route endpoint =
  match endpoint.meth with
  | `GET -> Dream.get endpoint.path endpoint.handler
  | `POST -> Dream.post endpoint.path endpoint.handler
  | `PUT -> Dream.put endpoint.path endpoint.handler
  | `PATCH -> Dream.patch endpoint.path endpoint.handler
  | `DELETE -> Dream.delete endpoint.path endpoint.handler

let dream_routes endpoints = List.map dream_route endpoints

let openapi_path path =
  path |> String.split_on_char '/'
  |> List.map (fun segment ->
      if String.length segment > 0 && segment.[0] = ':' then
        Printf.sprintf "{%s}" (String.sub segment 1 (String.length segment - 1))
      else segment)
  |> String.concat "/"

let method_name = function
  | `GET -> "get"
  | `POST -> "post"
  | `PUT -> "put"
  | `PATCH -> "patch"
  | `DELETE -> "delete"

let location_name = function
  | `Path -> "path"
  | `Query -> "query"
  | `Header -> "header"

let parameter_json parameter =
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
    | Some description -> [ ("description", `String description) ])

let response_json response =
  let content =
    match response.schema with
    | None -> []
    | Some schema ->
        [
          ( "content",
            `Assoc [ ("application/json", `Assoc [ ("schema", schema) ]) ] );
        ]
  in
  ( response.status,
    `Assoc (("description", `String response.description) :: content) )

let security_json = function
  | No_security -> []
  | Required_token ->
      [ ("security", `List [ `Assoc [ ("TokenAuth", `List []) ] ]) ]
  | Optional_token ->
      [ ("security", `List [ `Assoc [ ("TokenAuth", `List []) ]; `Assoc [] ]) ]

let operation_json endpoint =
  let request_body =
    match endpoint.request_schema with
    | None -> []
    | Some schema ->
        [
          ( "requestBody",
            `Assoc
              [
                ("required", `Bool true);
                ( "content",
                  `Assoc [ ("application/json", `Assoc [ ("schema", schema) ]) ]
                );
              ] );
        ]
  in
  `Assoc
    ([
       ("tags", `List (List.map (fun tag -> `String tag) endpoint.tags));
       ("summary", `String endpoint.summary);
       ("operationId", `String endpoint.operation_id);
       ("parameters", `List (List.map parameter_json endpoint.parameters));
       ("responses", `Assoc (List.map response_json endpoint.responses));
     ]
    @ request_body
    @ security_json endpoint.security)

let paths_json endpoints =
  let add endpoint paths =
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
    | `Assoc fields ->
        let component =
          match List.assoc_opt "x-component-name" fields with
          | Some (`String name) -> Some name
          | _ -> None
        in
        let value =
          fields
          |> List.remove_assoc "x-component-name"
          |> List.map (fun (name, value) -> name, schema value)
          |> fun fields -> `Assoc fields
        in
        (match component with
         | None -> value
         | Some name ->
             (match Hashtbl.find_opt components name with
              | None -> Hashtbl.add components name value
              | Some existing when existing = value -> ()
              | Some _ ->
                  invalid_arg
                    ("conflicting OpenAPI component schema: " ^ name));
             `Assoc [ ("$ref", `String ("#/components/schemas/" ^ name)) ])
    | `List values -> `List (List.map schema values)
    | value -> value
  in
  let endpoint endpoint =
    { endpoint with
      parameters =
        List.map
          (fun (parameter : parameter) ->
            { parameter with schema = schema parameter.schema })
          endpoint.parameters;
      request_schema = Option.map schema endpoint.request_schema;
      responses =
        List.map
          (fun (response : response) ->
            { response with schema = Option.map schema response.schema })
          endpoint.responses }
  in
  let endpoints = List.map endpoint endpoints in
  let schemas =
    Hashtbl.to_seq components |> List.of_seq
    |> List.sort (fun (left, _) (right, _) -> String.compare left right)
  in
  endpoints, schemas

let openapi_json ?(title = "OCaml Todo and RealWorld APIs") ?(version = "1.0.0")
    endpoints =
  let endpoints, schemas = componentize endpoints in
  `Assoc
    [
      ("openapi", `String "3.1.1");
      ("info", `Assoc [ ("title", `String title); ("version", `String version) ]);
      ("paths", `Assoc (paths_json endpoints));
      ( "components",
        `Assoc
          [
            ( "securitySchemes",
              `Assoc
                [
                  ( "TokenAuth",
                    `Assoc
                      [
                        ("type", `String "apiKey");
                        ("in", `String "header");
                        ("name", `String "Authorization");
                        ( "description",
                          `String "Use the complete value: Token <jwt>" );
                      ] );
                ] );
            ("schemas", `Assoc schemas);
          ] );
    ]
