module Clock = struct
  type t = { now : unit -> float }

  let create ~now = { now }
  let now clock = clock.now ()
end

module Randomness = struct
  type t = { bytes : int -> string }

  let create ~bytes = { bytes }
  let bytes randomness count = randomness.bytes count
end

module Password_hashing = struct
  type t = {
    hash : string -> string;
    verify : password:string -> string -> bool;
  }

  let create ~hash ~verify = { hash; verify }
  let hash password_hashing password = password_hashing.hash password

  let verify password_hashing ~password encoded =
    password_hashing.verify ~password encoded
end
