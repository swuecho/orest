open Lwt.Syntax

let endpoints ~readiness =
  let live _request = Http.json (Health_dto.json "up") in
  let ready request =
    let* readiness = readiness () in
    match readiness with
    | Ok () -> Http.json (Health_dto.json "up")
    | Error (App_error.Repository_failure details) ->
        Dream.error (fun log ->
            log ~request "Database readiness check failed: %s" details);
        Http.json ~status:`Service_Unavailable (Health_dto.json "down")
    | Error _ ->
        Dream.error (fun log ->
            log ~request "Database readiness check failed unexpectedly");
        Http.json ~status:`Service_Unavailable (Health_dto.json "down")
  in
  let schema = Health_dto.response_openapi_schema in
  [
    Endpoint.get "/health/live" live ~tags:[ "Health" ] ~summary:"Liveness check"
      ~operation_id:"getLiveness"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Process is running" ~schema () ];
    Endpoint.get "/health/ready" ready ~tags:[ "Health" ] ~summary:"Readiness check"
      ~operation_id:"getReadiness"
      ~responses:
        [
          Endpoint.response ~status:"200" ~description:"Database is ready" ~schema ();
          Endpoint.response ~status:"503" ~description:"Database is unavailable" ~schema
            ();
        ];
  ]
