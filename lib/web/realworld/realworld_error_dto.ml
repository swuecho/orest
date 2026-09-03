type t = { errors : (string * string list) list }

(* Field names are values and must become object keys. Deriving an association
   list would emit an array of pairs, which is a different wire contract. *)
let to_yojson response =
  `Assoc
    [
      ( "errors",
        `Assoc
          (List.map
             (fun (field, messages) ->
               (field, `List (List.map (fun message -> `String message) messages)))
             response.errors) );
    ]

let one field message = to_yojson { errors = [ (field, [ message ]) ] }

let validation errors =
  let add fields ({ Validation.field; message } : Validation.error) =
    let messages = Option.value ~default:[] (List.assoc_opt field fields) in
    (field, messages @ [ message ]) :: List.remove_assoc field fields
  in
  to_yojson { errors = List.fold_left add [] errors |> List.rev }

(* Error keys are dynamic field/resource names, so the inner map needs an
   additionalProperties schema rather than a fixed record derivation. *)
let response_openapi_schema =
  `Assoc
    [
      ("type", `String "object");
      ( "properties",
        `Assoc
          [
            ( "errors",
              `Assoc
                [
                  ("type", `String "object");
                  ( "additionalProperties",
                    Openapi_schema_runtime.array (`Assoc [ ("type", `String "string") ])
                  );
                ] );
          ] );
      ("required", `List [ `String "errors" ]);
      ("additionalProperties", `Bool false);
      ("x-component-name", `String "ErrorResponse");
    ]
