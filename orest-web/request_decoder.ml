(* Scalar codecs used by path parameters and query/header inputs live in
   {!Scalar_codec}; re-exported here so existing [Request_decoder.Codec] uses keep
   working. *)
module Codec = Scalar_codec

type 'a t = {
  parameters : Api_contract.parameter list;
  decode : Dream.request -> ('a, App_error.t) result;
}

let parameters decoder = decoder.parameters
let decode decoder = decoder.decode
let succeed value = { parameters = []; decode = (fun _ -> Ok value) }

let parse ~name codec value =
  Codec.parse codec value |> Result.map_error (App_error.invalid name)

(* A single decoded input, carrying the OpenAPI parameter it documents. *)
let descriptor ?description ~required ~location ~name ~schema decode =
  {
    parameters = [ { Api_contract.name; location; required; description; schema } ];
    decode;
  }

let required_query ?description ~name codec =
  descriptor ?description ~required:true ~location:`Query ~name
    ~schema:(Codec.schema codec) (fun request ->
      match Dream.query request name with
      | None -> Error (App_error.invalid name "is required")
      | Some value -> parse ~name codec value)

let optional_query ?description ~name codec =
  descriptor ?description ~required:false ~location:`Query ~name
    ~schema:(Codec.schema codec) (fun request ->
      match Dream.query request name with
      | None -> Ok None
      | Some value -> parse ~name codec value |> Result.map Option.some)

let repeated_query ?description ~name codec =
  let schema = `Assoc [ ("type", `String "array"); ("items", Codec.schema codec) ] in
  descriptor ?description ~required:false ~location:`Query ~name ~schema (fun request ->
      Dream.queries request name |> Validation.traverse (parse ~name codec))

let required_header ?description ~name codec =
  descriptor ?description ~required:true ~location:`Header ~name
    ~schema:(Codec.schema codec) (fun request ->
      match Dream.header request name with
      | None -> Error (App_error.invalid name "is required")
      | Some value -> parse ~name codec value)

let optional_header ?description ~name codec =
  descriptor ?description ~required:false ~location:`Header ~name
    ~schema:(Codec.schema codec) (fun request ->
      match Dream.header request name with
      | None -> Ok None
      | Some value -> parse ~name codec value |> Result.map Option.some)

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
    | Ok left_value, Ok right_value -> Ok (left_value, right_value)
    | Error left, Error right -> Error (combine_errors left right)
    | Error error, Ok _ | Ok _, Error error -> Error error
  in
  { parameters = left.parameters @ right.parameters; decode }

(* Validation runs while decoding, so an invalid parameter is reported with the other
   request errors rather than when the handler first reads it. *)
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
