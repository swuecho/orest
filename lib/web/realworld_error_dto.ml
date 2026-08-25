(* Error keys are dynamic field/resource names, so this schema cannot be
   represented by a fixed OCaml record like the other DTOs. *)
let response_openapi_schema =
  `Assoc
    [ ("type", `String "object");
      ("properties",
       `Assoc
         [ ("errors",
            `Assoc
              [ ("type", `String "object");
                ("additionalProperties",
                 Openapi_schema_runtime.array
                   (`Assoc [ ("type", `String "string") ])) ]) ]);
      ("required", `List [ `String "errors" ]);
      ("additionalProperties", `Bool false) ]
