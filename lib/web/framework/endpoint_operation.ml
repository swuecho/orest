(* The operation id of the endpoint that answered a request. The compiled handler sets
   it before doing any work; the request-level telemetry span reads it afterwards, so a
   span can be named by the contract operation even though the router only knows the
   path. A request answered by the fallbacks (404/405) has no operation id. *)

let field : string Dream.field =
  Dream.new_field ~name:"operation_id" ~show_value:Fun.id ()

let set request operation_id = Dream.set_field request field operation_id
let current request = Dream.field request field
