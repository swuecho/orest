open Orest_web

(* Wire modules expose the names expected by Api_codec.of_module. The schema
   deriver names the schema for [type t] [t_openapi_schema]. *)
module Create_item = struct
  type t = { name : string }
  [@@deriving of_yojson { strict = true }, openapi_schema]
  [@@openapi.component "ExampleCreateItem"]

  let openapi_schema = t_openapi_schema

  let validate { name } =
    let name = String.trim name in
    if name = "" then Validation.invalid "name" "must not be empty"
    else Validation.valid name
end

module Item = struct
  type t = { id : int; name : string }
  [@@deriving to_yojson, openapi_schema] [@@openapi.component "ExampleItem"]

  let openapi_schema = t_openapi_schema
  let of_domain (id, name) = { id; name }
end

module Error_body = struct
  type t = { message : string }
  [@@deriving to_yojson, openapi_schema] [@@openapi.component "ExampleError"]

  let json message = to_yojson { message }
end

let policy =
  Endpoint.json_policy ~schema:Error_body.t_openapi_schema
    ~error_body:(fun error -> Error_body.json (Error_policy.error_message error))
    ~request_error_body:(fun error ->
      Error_body.json (Error_policy.request_error_message error))
    ~request_error_status:(function
      | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
      | error -> Error_policy.status_of_request_error error)
    ()

let request_codec =
  Api_codec.Request.of_module (module Create_item) ~validate:Create_item.validate

let item_codec =
  Api_codec.Response.of_module (module Item)
  |> Api_codec.Response.contramap Item.of_domain

let response_codec =
  Api_codec.Response.wrap ~key:"item" ~component:"ExampleItemResponse" item_codec

let endpoint =
  Endpoint.Json.post
    Route.(root / "items")
    (fun context ->
      (* A real handler calls a service with the validated name. *)
      App_effect.return (1, Handler_context.body context))
    ~auth:Authentication.public ~request:Endpoint.no_request ~policy
    ~summary:"Create an item" ~operation_id:"exampleCreateItem" ~body:request_codec
    ~response:
      (Endpoint.json_response ~status:`Created ~description:"Created item"
         response_codec)

let () =
  let handler = Dream.router (Endpoint.dream_routes [ endpoint ]) in
  List.iter
    (fun (label, json) ->
      let reply =
        Orest_web_testing.Http_harness.send handler ~method_:`POST ~json "/items"
      in
      Printf.printf "%s: %d %s\n" label reply.status reply.body)
    [
      ("Valid", {|{"name":"  Notebook  "}|});
      ("Validation failure", {|{"name":" "}|});
      ("Malformed JSON", "{");
    ];
  let collection = Api_codec.Response.(wrap ~key:"items" (list item_codec)) in
  Printf.printf "Collection: %s\n"
    (Yojson.Safe.to_string
       (Api_codec.Response.encode collection [ (1, "Notebook"); (2, "Pen") ]))
