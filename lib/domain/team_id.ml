type t = int64

let of_int64 value = value
let to_int64 value = value
let equal = Int64.equal

(* Wire codec. The id crosses as a string and documents a branded [TeamId] component,
   so a generated client cannot pass it where another id is expected. Deriving on a
   domain record picks these up, so the record is its own wire type. *)
let to_yojson value = Id.to_yojson (to_int64 value)
let of_yojson json = Result.map of_int64 (Id.of_yojson json)
let t_openapi_schema = Openapi_schema_runtime.brand "TeamId" Id.t_openapi_schema
