type t = int64

let of_int64 value = value
let to_int64 value = value
let equal = Int64.equal

(* Wire codec for the branded [ProjectId] component; see {!Team_id}. *)
let to_yojson value = Id.to_yojson (to_int64 value)
let of_yojson json = Result.map of_int64 (Id.of_yojson json)
let t_openapi_schema = Openapi_schema_runtime.brand "ProjectId" Id.t_openapi_schema
