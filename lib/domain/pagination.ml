module Limit = struct
  type t = int32

  let of_int32 value =
    if Int32.compare value 1l < 0 || Int32.compare value 100l > 0 then
      Error "must be between 1 and 100"
    else Ok value

  let parse value =
    match Int32.of_string_opt value with
    | None -> Error "is invalid"
    | Some value -> of_int32 value

  let default = 20l
end

module Offset = struct
  type t = int32

  let of_int32 value =
    if Int32.compare value 0l < 0 then Error "must be greater than or equal to 0"
    else Ok value

  let parse value =
    match Int32.of_string_opt value with
    | None -> Error "is invalid"
    | Some value -> of_int32 value

  let zero = 0l
end

type t = { limit : Limit.t; offset : Offset.t }

let make ~limit ~offset = { limit; offset }
let default = { limit = Limit.default; offset = Offset.zero }
let limit pagination = pagination.limit
let offset pagination = pagination.offset
