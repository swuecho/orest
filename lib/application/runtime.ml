module Randomness = struct
  type t = { bytes : int -> string }

  let create ~bytes = { bytes }
  let bytes randomness count = randomness.bytes count
end
