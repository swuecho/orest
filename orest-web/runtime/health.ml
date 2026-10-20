(* Probe documents are records rather than hand-built JSON so the schema derives. *)
type response = { status : string } [@@deriving yojson, openapi_schema]

let json status = response_to_yojson { status }

let status_codec status =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:response_to_yojson
    ~decode:response_of_yojson
  |> Api_codec.Response.contramap (fun () -> { status })

(* Any readiness failure answers 503 with the same document shape as success, so probes
   need only the status code and the body stays machine-readable. *)
let readiness_policy =
  Error_policy.make ~schema:response_openapi_schema
    ~error_body:(fun _ -> json "down")
    ~error_status:(fun _ -> `Service_Unavailable)
    ~error_responses:
      [
        Response.documented ~status:"503" ~description:"Database is unavailable"
          ~schema:response_openapi_schema ();
      ]
    ()

(* Liveness has no failure path of its own, so it documents none of the application
   error catalogue. *)
let liveness_policy = Error_policy.make ~error_responses:[] ()

let liveness () =
  Spec.get ~security:Authentication.Security.public ~tags:[ "Health" ]
    ~summary:"Liveness check" ~operation_id:"getLiveness" ~policy:liveness_policy
    ~response:(Response.json ~description:"Process is running" (status_codec "up"))
    Route.(root / "health" / "live")

let readiness_spec () =
  Spec.get ~security:Authentication.Security.public ~tags:[ "Health" ]
    ~summary:"Readiness check" ~operation_id:"getReadiness" ~policy:readiness_policy
    ~response:(Response.json ~description:"Database is ready" (status_codec "up"))
    Route.(root / "health" / "ready")

let specs () = [ Spec.Any (liveness ()); Spec.Any (readiness_spec ()) ]

let endpoints ~readiness =
  [
    Endpoint.implement (liveness ()) ~auth:Authentication.public (fun () () ->
        App_effect.return ());
    Endpoint.implement (readiness_spec ()) ~auth:Authentication.public (fun () () ->
        readiness ());
  ]
