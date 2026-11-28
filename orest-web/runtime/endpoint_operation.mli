(** The operation id and route template that {!Router.handler} records.

    It is set on the request before the endpoint runs.

    {!Orest_web_runtime.Server.handler} installs the request telemetry before routing,
    and the endpoint handler records its operation on the request, so a finished request
    can be named by the contract operation and reported with the route template
    ([http.route]) rather than the concrete path. *)

type operation = { operation_id : string; route : string }

val set : Http.request -> operation_id:string -> route:string -> unit
val current : Http.request -> operation option
