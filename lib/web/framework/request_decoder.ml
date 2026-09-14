type 'a t = {
  parameters : Api_contract.parameter list;
  decode : Dream.request -> ('a, App_error.t) result;
}

let parameters decoder = decoder.parameters
let decode decoder = decoder.decode
let succeed value = { parameters = []; decode = (fun _request -> Ok value) }

let parameter descriptor =
  {
    parameters = [ Parameter.metadata descriptor ];
    decode = Parameter.decode descriptor;
  }

let map f decoder =
  { decoder with decode = (fun request -> decoder.decode request |> Result.map f) }

(* [default fallback decoder] turns an optional parameter into one that is always
   present, without the caller repeating [Option.value] at every use site. *)
let default fallback decoder = map (Option.value ~default:fallback) decoder

let combine_errors left right =
  match (left, right) with
  | App_error.Invalid_input left, App_error.Invalid_input right ->
      App_error.Invalid_input (left @ right)
  | error, _ -> error

let both left right =
  let decode request =
    match (left.decode request, right.decode request) with
    | Ok left, Ok right -> Ok (left, right)
    | Error left, Error right -> Error (combine_errors left right)
    | Error error, Ok _ | Ok _, Error error -> Error error
  in
  { parameters = left.parameters @ right.parameters; decode }

let validate validate decoder =
  let decode request =
    let open Result.Syntax in
    let* value = decoder.decode request in
    validate value |> Result.map_error App_error.invalid_input
  in
  { decoder with decode }

module Syntax = struct
  let ( let+ ) decoder f = map f decoder
  let ( and+ ) = both
end

let required_query ?description ~name codec =
  parameter (Parameter.required_query ?description ~name codec)

let optional_query ?description ~name codec =
  parameter (Parameter.optional_query ?description ~name codec)

let repeated_query ?description ~name codec =
  parameter (Parameter.repeated_query ?description ~name codec)

let required_header ?description ~name codec =
  parameter (Parameter.required_header ?description ~name codec)

let optional_header ?description ~name codec =
  parameter (Parameter.optional_header ?description ~name codec)
