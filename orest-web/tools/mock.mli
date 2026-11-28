(** Serve a contract as a mock, so a consumer can develop against the documented shapes
    without a database.

    Every documented operation answers an example of its first success response;
    unmatched paths answer a JSON [404]. *)

val serve :
  title:string -> interface:string -> port:int -> Api_contract.operation list -> unit
(** Blocks until the server stops. *)
