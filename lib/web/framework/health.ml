(* Probe documents are records rather than hand-built JSON so the schema derives. *)
type response = { status : string } [@@deriving to_yojson, openapi_schema]

let json status = response_to_yojson { status }

let status_codec status =
  Api_codec.Response.make ~schema:response_openapi_schema ~encode:(fun () ->
      json status)

(* Any readiness failure answers 503 with the same document shape as success, so probes
   need only the status code and the body stays machine-readable. *)
let down request error =
  Error_policy.log_error request error;
  Dream.json ~status:`Service_Unavailable (Yojson.Safe.to_string (json "down"))

let readiness_policy =
  Endpoint.policy
    ~error_responses:
      [
        Endpoint.response ~status:"503" ~description:"Database is unavailable"
          ~schema:response_openapi_schema ();
      ]
    ~respond_error:down ()

(* Liveness has no failure path of its own, so it documents none of the application
   error catalogue. *)
let liveness_policy = Endpoint.policy ~error_responses:[] ()

let endpoints ~readiness =
  [
    Endpoint.Json.get
      Route.(root / "health" / "live")
      (fun _context -> App_effect.return ())
      ~auth:Authentication.public ~request:Endpoint.no_request ~tags:[ "Health" ]
      ~summary:"Liveness check" ~operation_id:"getLiveness" ~policy:liveness_policy
      ~response:
        (Endpoint.json_response ~description:"Process is running" (status_codec "up"));
    Endpoint.Json.get
      Route.(root / "health" / "ready")
      (fun _context -> readiness ())
      ~auth:Authentication.public ~request:Endpoint.no_request ~tags:[ "Health" ]
      ~summary:"Readiness check" ~operation_id:"getReadiness" ~policy:readiness_policy
      ~response:
        (Endpoint.json_response ~description:"Database is ready" (status_codec "up"));
  ]
