open Orest_web

(* Wire modules expose their JSON functions and schema under matching names. The schema
   deriver names the schema for [type t] [t_openapi_schema]. *)
module Create_item = struct
  type t = { name : string }
  [@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]
  [@@openapi.component "ExampleCreateItem"]

  let openapi_schema = t_openapi_schema

  let validate { name } =
    let name = String.trim name in
    if name = "" then Validation.invalid "name" "must not be empty"
    else Validation.valid name
end

module Item = struct
  type t = { id : int; name : string }
  [@@deriving yojson, openapi_schema] [@@openapi.component "ExampleItem"]

  let openapi_schema = t_openapi_schema
  let of_domain (id, name) = { id; name }
end

module Error_body = struct
  type t = { message : string }
  [@@deriving to_yojson, openapi_schema] [@@openapi.component "ExampleError"]

  let json message = to_yojson { message }
end

let policy =
  Error_policy.make ~schema:Error_body.t_openapi_schema
    ~error_body:(fun error -> Error_body.json (Error_policy.error_message error))
    ~request_error_body:(fun error ->
      Error_body.json (Error_policy.request_error_message error))
    ~request_error_status:(function
      | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
      | error -> Error_policy.status_of_request_error error)
    ()

let request_codec =
  Api_codec.Request.make ~decode:Create_item.of_yojson ~encode:Create_item.to_yojson
    ~schema:Create_item.openapi_schema ~validate:Create_item.validate

let item_codec =
  Api_codec.Response.make ~encode:Item.to_yojson ~decode:Item.of_yojson
    ~schema:Item.openapi_schema
  |> Api_codec.Response.contramap Item.of_domain

let response_codec =
  Api_codec.Response.wrap ~key:"item" ~component:"ExampleItemResponse" item_codec

let endpoint =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~policy ~summary:"Create an item" ~operation_id:"exampleCreateItem"
       ~body:request_codec
       ~response:
         (Response.json ~status:`Created ~description:"Created item" response_codec)
       ~security:Authentication.Security.public
       Route.(root / "items"))
    (fun _actor name ->
      (* A real handler calls a service with the validated name. *)
      App_effect.return (1, name))

let () =
  let handler = Dream.router (Orest_web_runtime.Dream_adapter.routes [ endpoint ]) in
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
