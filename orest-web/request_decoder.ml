(* Scalar codecs used by path parameters and query/header inputs live in
   {!Scalar_codec}; re-exported here so existing [Request_decoder.Codec] uses keep
   working. *)
module Codec = Scalar_codec

(* Decoding succeeds eagerly so that an invalid parameter is answered before the handler
   runs, but the decoded value is wrapped in a thunk. Deferring the value lets
   {!no_input}, whose result is never observed, be polymorphic; it is the implicit
   default for endpoints that declare no query or header inputs. *)
type 'a t = {
  parameters : Api_contract.parameter list;
  decode_lazy : Dream.request -> ('a Lazy.t, App_error.t) result;
}

let parameters decoder = decoder.parameters
let decode_lazy decoder = decoder.decode_lazy
let decode decoder request = decoder.decode_lazy request |> Result.map Lazy.force

let no_input : 'a. 'a t =
  {
    parameters = [];
    decode_lazy =
      (fun _ ->
        Ok
          (lazy
            (invalid_arg
               "request decoder: this endpoint declared no query or header inputs")));
  }

let succeed value = { parameters = []; decode_lazy = (fun _ -> Ok (lazy value)) }

let parse ~name codec value =
  Codec.parse codec value |> Result.map_error (App_error.invalid name)

(* A single decoded input, carrying the OpenAPI parameter it documents. *)
let descriptor ?description ~required ~location ~name ~schema decode =
  {
    parameters = [ { Api_contract.name; location; required; description; schema } ];
    decode_lazy =
      (fun request -> decode request |> Result.map (fun value -> lazy value));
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
  {
    decoder with
    decode_lazy =
      (fun request ->
        decoder.decode_lazy request
        |> Result.map (fun value -> lazy (f (Lazy.force value))));
  }

(* [default fallback decoder] turns an optional parameter into one that is always
   present, without the caller repeating [Option.value] at every use site. *)
let default fallback decoder = map (Option.value ~default:fallback) decoder

let combine_errors left right =
  match (left, right) with
  | App_error.Invalid_input left, App_error.Invalid_input right ->
      App_error.Invalid_input (left @ right)
  | error, _ -> error

let both left right =
  let decode_lazy request =
    match (left.decode_lazy request, right.decode_lazy request) with
    | Ok left_value, Ok right_value ->
        Ok (lazy (Lazy.force left_value, Lazy.force right_value))
    | Error left, Error right -> Error (combine_errors left right)
    | Error error, Ok _ | Ok _, Error error -> Error error
  in
  { parameters = left.parameters @ right.parameters; decode_lazy }

(* Validation runs while decoding, so an invalid parameter is reported with the other
   request errors rather than when the handler first reads it. *)
let validate validate decoder =
  let decode_lazy request =
    let open Result.Syntax in
    let* value = decoder.decode_lazy request in
    validate (Lazy.force value)
    |> Result.map (fun value -> lazy value)
    |> Result.map_error App_error.invalid_input
  in
  { decoder with decode_lazy }

module Syntax = struct
  let ( let+ ) decoder f = map f decoder
  let ( and+ ) = both
end
