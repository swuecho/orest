(* A mock server derived from the contract. Each documented operation answers with an
   example of its first success response, generated from the response schema, so a
   consumer (the UI, or another service's tests) can run against the contract without the
   real ports. Unmatched paths answer JSON 404. This is deliberately shallow: it produces
   a valid example, not a stateful implementation. *)

let rec example_at ?(depth = 0) schema =
  if depth > 8 then `Null
  else
    match schema with
    | `Assoc fields -> example_of_fields ~depth fields
    | `List (first :: _) -> example_at ~depth first
    | _ -> `Null

and example_of_fields ~depth fields =
  match List.assoc_opt "enum" fields with
  | Some (`List (first :: _)) -> first
  | _ -> (
      match List.assoc_opt "oneOf" fields with
      | Some (`List (first :: _)) -> example_at ~depth:(depth + 1) first
      | _ -> (
          match List.assoc_opt "anyOf" fields with
          | Some (`List branches) ->
              let concrete =
                List.filter
                  (fun branch -> branch <> `Assoc [ ("type", `String "null") ])
                  branches
              in
              example_at ~depth:(depth + 1)
                (match concrete with first :: _ -> first | [] -> `Null)
          | _ -> (
              match List.assoc_opt "type" fields with
              | Some (`String "object") -> example_object ~depth fields
              | Some (`String "array") -> example_array ~depth fields
              | Some (`String "string") -> example_string fields
              | Some (`String "integer") -> example_integer fields
              | Some (`String "number") -> `Float 0.
              | Some (`String "boolean") -> `Bool true
              | Some (`String "null") -> `Null
              | Some (`List (first :: _)) -> example_at ~depth first
              | _ -> (
                  match List.assoc_opt "properties" fields with
                  | Some _ -> example_object ~depth fields
                  | None -> `Null))))

and example_object ~depth fields =
  let properties =
    match List.assoc_opt "properties" fields with
    | Some (`Assoc properties) -> properties
    | _ -> []
  in
  let required =
    match List.assoc_opt "required" fields with
    | Some (`List names) ->
        List.filter_map (function `String name -> Some name | _ -> None) names
    | _ -> []
  in
  let names =
    required
    @ List.filter_map
        (fun (name, _) -> if List.mem name required then None else Some name)
        properties
  in
  `Assoc
    (List.map
       (fun name -> (name, example_at ~depth:(depth + 1) (List.assoc name properties)))
       names)

and example_array ~depth fields =
  match List.assoc_opt "items" fields with
  | Some items -> `List [ example_at ~depth:(depth + 1) items ]
  | None -> `List []

and example_string fields =
  match List.assoc_opt "format" fields with
  | Some (`String "date") -> `String "2024-01-01"
  | Some (`String "date-time") -> `String "2024-01-01T00:00:00Z"
  | Some (`String "uuid") -> `String "00000000-0000-4000-8000-000000000000"
  | Some (`String "int64") -> `String "1"
  | _ -> `String "string"

and example_integer fields =
  match List.assoc_opt "minimum" fields with
  | Some (`Int value) -> `Int value
  | Some (`Float value) -> `Int (int_of_float value)
  | _ -> `Int 0

let example schema = example_at schema

(* A [default] response is one the handler builds whole; the mock answers it as a
   [200] in its first documented media type. *)
let success_response (operation : Api_contract.operation) =
  List.find_opt
    (fun (response : Api_contract.response) ->
      match int_of_string_opt response.status with
      | Some status -> status >= 200 && status < 300
      | None -> String.equal response.status "default")
    operation.responses

let respond (operation : Api_contract.operation) =
  match success_response operation with
  | None -> Lwt.return (Http.empty `No_Content)
  | Some (response : Api_contract.response) -> (
      let status =
        Http.int_to_status
          (Option.value (int_of_string_opt response.status) ~default:200)
      in
      match (response.schema, response.media_types) with
      | Some schema, "application/json" :: _ ->
          Lwt.return (Http.json ~status (Yojson.Safe.to_string (example_at schema)))
      | Some _, media_type :: _ ->
          Lwt.return (Http.bytes ~status ~content_type:media_type "")
      | Some _, [] | None, _ -> Lwt.return (Http.empty status))

let route (operation : Api_contract.operation) =
  let handler _request = respond operation in
  match operation.meth with
  | `GET -> Router.get operation.path handler
  | `POST -> Router.post operation.path handler
  | `PUT -> Router.put operation.path handler
  | `PATCH -> Router.patch operation.path handler
  | `DELETE -> Router.delete operation.path handler

let handler operations =
  Router.router
    (List.map route operations
    @ [
        Router.any "/**" (fun _request ->
            Lwt.return
              (Http.json ~status:`Not_Found {|{"error":"not found","code":"not_found"}|}));
      ])
