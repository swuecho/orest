open Lwt.Syntax

let endpoints ~readiness =
  let live _request = Http.json (Health_dto.json "up") in
  let ready request =
    let* readiness = readiness () in
    match readiness with
    | Ok () -> Http.json (Health_dto.json "up")
    | Error
        (App_error.Infrastructure_failure (failure : App_error.infrastructure_failure))
      ->
        Dream.error (fun log ->
            log ~request "Database readiness operation %s failed (%s): %s"
              failure.operation
              (App_error.infrastructure_kind_name failure.kind)
              failure.diagnostic);
        Http.json ~status:`Service_Unavailable (Health_dto.json "down")
    | Error _ ->
        Dream.error (fun log ->
            log ~request "Database readiness check failed unexpectedly");
        Http.json ~status:`Service_Unavailable (Health_dto.json "down")
  in
  let schema = Health_dto.response_openapi_schema in
  [
    Endpoint.Raw.get "/health/live" live ~tags:[ "Health" ] ~summary:"Liveness check"
      ~operation_id:"getLiveness"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Process is running" ~schema () ];
    Endpoint.Raw.get "/health/ready" ready ~tags:[ "Health" ] ~summary:"Readiness check"
      ~operation_id:"getReadiness"
      ~responses:
        [
          Endpoint.response ~status:"200" ~description:"Database is ready" ~schema ();
          Endpoint.response ~status:"503" ~description:"Database is unavailable" ~schema
            ();
        ];
  ]
