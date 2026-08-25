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

let make ?(tags = []) ?(parameters = []) ?request_schema
    ?(responses = [ response ~status:"200" ~description:"Successful response" () ])
    ?(security = No_security) ~meth ~operation_id ~summary path handler =
  { meth; path; tags; summary; operation_id; parameters; request_schema;
    responses; security; handler }

let get = make ~meth:`GET
let post = make ~meth:`POST
let put = make ~meth:`PUT
let patch = make ~meth:`PATCH
let delete = make ~meth:`DELETE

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
    ([ ("name", `String parameter.name);
       ("in", `String (location_name parameter.location));
       ("required", `Bool parameter.required);
       ("schema", parameter.schema) ]
    @ match parameter.description with
      | None -> []
      | Some description -> [ ("description", `String description) ])

let response_json response =
  let content =
    match response.schema with
    | None -> []
    | Some schema ->
        [ ("content",
           `Assoc
             [ ("application/json",
                `Assoc [ ("schema", schema) ]) ]) ]
  in
  (response.status,
   `Assoc (("description", `String response.description) :: content))

let security_json = function
  | No_security -> []
  | Required_token -> [ ("security", `List [ `Assoc [ ("TokenAuth", `List []) ] ]) ]
  | Optional_token ->
      [ ("security",
         `List [ `Assoc [ ("TokenAuth", `List []) ]; `Assoc [] ]) ]

let operation_json endpoint =
  let request_body =
    match endpoint.request_schema with
    | None -> []
    | Some schema ->
        [ ("requestBody",
           `Assoc
             [ ("required", `Bool true);
               ("content",
                `Assoc
                  [ ("application/json",
                     `Assoc [ ("schema", schema) ]) ]) ]) ]
  in
  `Assoc
    ([ ("tags", `List (List.map (fun tag -> `String tag) endpoint.tags));
       ("summary", `String endpoint.summary);
       ("operationId", `String endpoint.operation_id);
       ("parameters", `List (List.map parameter_json endpoint.parameters));
       ("responses", `Assoc (List.map response_json endpoint.responses)) ]
    @ request_body @ security_json endpoint.security)

let paths_json endpoints =
  let add endpoint paths =
    let path = openapi_path endpoint.path in
    let operation = (method_name endpoint.meth, operation_json endpoint) in
    let existing = Option.value ~default:[] (List.assoc_opt path paths) in
    (path, operation :: existing) :: List.remove_assoc path paths
  in
  List.fold_right add endpoints []
  |> List.map (fun (path, operations) -> (path, `Assoc operations))

let openapi_json ?(title = "Todo Backend API") ?(version = "1.0.0") endpoints =
  `Assoc
    [ ("openapi", `String "3.1.1");
      ("info",
       `Assoc [ ("title", `String title); ("version", `String version) ]);
      ("paths", `Assoc (paths_json endpoints));
      ("components",
       `Assoc
         [ ("securitySchemes",
            `Assoc
              [ ("TokenAuth",
                 `Assoc
                   [ ("type", `String "apiKey");
                     ("in", `String "header");
                     ("name", `String "Authorization");
                     ("description",
                      `String "Use the complete value: Token <jwt>") ]) ]) ]) ]
