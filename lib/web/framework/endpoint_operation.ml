(* The operation id and route template of the endpoint that answered a request. The
   compiled handler sets both before doing any work; the request-level telemetry reads
   them afterwards, so a span is named by the contract operation and reported with the
   low-cardinality route template rather than the concrete path. A request answered by the
   fallbacks (404/405) has no operation. *)

type operation = { operation_id : string; route : string }

let field : operation Dream.field =
  Dream.new_field ~name:"operation"
    ~show_value:(fun operation -> operation.operation_id)
    ()

let set request ~operation_id ~route =
  Dream.set_field request field { operation_id; route }

let current request = Dream.field request field
