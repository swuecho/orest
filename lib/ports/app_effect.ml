type 'a t = ('a, App_error.t) result Lwt.t

let return value = Lwt.return (Ok value)
let fail error = Lwt.return (Error error)
let of_result result = Lwt.return result
let map f computation = Lwt.map (Result.map f) computation
let map_error f computation = Lwt.map (Result.map_error f) computation

let bind computation continue =
  Lwt.bind computation (function
    | Ok value -> continue value
    | Error _ as error -> Lwt.return error)

let both left right = bind left (fun left -> map (fun right -> (left, right)) right)

module Syntax = struct
  let ( let* ) = bind
  let ( let+ ) computation f = map f computation
  let ( and* ) = both
  let ( and+ ) = both
end
