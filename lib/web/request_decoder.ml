type 'a t = {
  parameters : Api_contract.parameter list;
  decode : Dream.request -> ('a, App_error.t) result Lwt.t;
}

let parameters decoder = decoder.parameters
let decode decoder = decoder.decode

let succeed value =
  { parameters = []; decode = (fun _request -> Lwt_result.return value) }

let parameter ?description ~required ~location ~name schema =
  ({ name; location; required; description; schema } : Api_contract.parameter)

let path ?description ~name ~schema parse =
  let decode request =
    Dream.param request name |> parse
    |> Result.map_error (App_error.invalid name)
    |> Lwt.return
  in
  {
    parameters = [ parameter ?description ~required:true ~location:`Path ~name schema ];
    decode;
  }

let optional_query ?description ~name ~schema () =
  {
    parameters =
      [ parameter ?description ~required:false ~location:`Query ~name schema ];
    decode = (fun request -> Lwt_result.return (Dream.query request name));
  }

let map f decoder =
  { decoder with decode = (fun request -> decoder.decode request |> Lwt_result.map f) }

let both left right =
  let decode request =
    let open Lwt_result.Syntax in
    let* left = left.decode request in
    let+ right = right.decode request in
    (left, right)
  in
  { parameters = left.parameters @ right.parameters; decode }

let validate validate decoder =
  let decode request =
    let open Lwt_result.Syntax in
    let* value = decoder.decode request in
    validate value |> Result.map_error App_error.invalid_input |> Lwt.return
  in
  { decoder with decode }

module Syntax = struct
  let ( let+ ) decoder f = map f decoder
  let ( and+ ) = both
end
