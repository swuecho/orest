(** A mock server generated from the contract.

    {!handler} mounts one route per documented operation and answers it with an example
    of the operation's first [2xx] response, generated from that response's JSON Schema.
    An operation whose success the handler builds whole (a [default] response, see
    [Response.http]) is answered [200] with an empty body of its first media type.
    Unmatched paths answer a JSON [404]. A consumer (the UI, or another service's tests)
    can therefore run against the contract without the real ports or database.

    The generated example is shallow and stateless: it reflects the documented shape,
    not application state, and should be replaced by a real implementation when a test
    needs behaviour. *)

val handler : Api_contract.operation list -> Dream.handler

val example : Yojson.Safe.t -> Yojson.Safe.t
(** An example value for a JSON Schema, for callers that want the generator directly. *)
