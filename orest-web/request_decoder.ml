(* A decoder reads its inputs from a request and writes them back from an ['r], so a
   server and a client share one description. [let+] changes only the decoded value;
   [field] changes only what an encoded value is read from. *)

type location = [ `Query | `Header ]

type ('r, 'a) t = {
  parameters : Api_contract.parameter list;
  decode : Http.request -> ('a, App_error.t) result;
  encode : 'r -> (location * string * string) list;
}

let parameters decoder = decoder.parameters
let decode decoder = decoder.decode
let encode decoder = decoder.encode

let succeed value =
  { parameters = []; decode = (fun _ -> Ok value); encode = (fun _ -> []) }

let parse ~name codec value =
  Scalar_codec.parse codec value |> Result.map_error (App_error.invalid name)

(* A single input, carrying the OpenAPI parameter it documents. *)
let descriptor ?description ~required ~location ~name ~schema decode encode =
  {
    parameters =
      [
        {
          Api_contract.name;
          location :> Api_contract.parameter_location;
          required;
          description;
          schema;
        };
      ];
    decode;
    encode;
  }

let lookup location request name =
  match location with
  | `Query -> Http.query request name
  | `Header -> Http.header request name

let required location ?description ~name codec =
  descriptor ?description ~required:true ~location ~name
    ~schema:(Scalar_codec.schema codec)
    (fun request ->
      match lookup location request name with
      | None -> Error (App_error.invalid name "is required")
      | Some value -> parse ~name codec value)
    (fun value -> [ (location, name, Scalar_codec.print codec value) ])

let optional location ?description ~name codec =
  descriptor ?description ~required:false ~location ~name
    ~schema:(Scalar_codec.schema codec)
    (fun request ->
      match lookup location request name with
      | None -> Ok None
      | Some value -> parse ~name codec value |> Result.map Option.some)
    (function
      | None -> [] | Some value -> [ (location, name, Scalar_codec.print codec value) ])

let required_query ?description ~name codec = required `Query ?description ~name codec
let optional_query ?description ~name codec = optional `Query ?description ~name codec
let required_header ?description ~name codec = required `Header ?description ~name codec
let optional_header ?description ~name codec = optional `Header ?description ~name codec

let repeated_query ?description ~name codec =
  let schema =
    `Assoc [ ("type", `String "array"); ("items", Scalar_codec.schema codec) ]
  in
  descriptor ?description ~required:false ~location:`Query ~name ~schema
    (fun request ->
      Http.queries request name |> Validation.traverse (parse ~name codec))
    (List.map (fun value -> (`Query, name, Scalar_codec.print codec value)))

let map f decoder =
  {
    parameters = decoder.parameters;
    decode = (fun request -> Result.map f (decoder.decode request));
    encode = decoder.encode;
  }

(* [default fallback decoder] turns an optional parameter into one that is always
   present, without the caller repeating [Option.value] at every use site. A client
   sends every value, the fallback included, so the request states what it asks for. *)
let default fallback decoder =
  {
    parameters = decoder.parameters;
    decode =
      (fun request ->
        Result.map (Option.value ~default:fallback) (decoder.decode request));
    encode = (fun value -> decoder.encode (Some value));
  }

let field get decoder =
  {
    parameters = decoder.parameters;
    decode = decoder.decode;
    encode = (fun value -> decoder.encode (get value));
  }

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
  {
    parameters = left.parameters @ right.parameters;
    decode;
    encode = (fun value -> left.encode value @ right.encode value);
  }

(* Validation runs while decoding, so an invalid parameter is reported with the other
   request errors rather than when the handler first uses it. *)
let validate validate decoder =
  let decode request =
    let open Result.Syntax in
    let* value = decoder.decode request in
    validate value |> Result.map_error App_error.invalid_input
  in
  { parameters = decoder.parameters; decode; encode = decoder.encode }

module Syntax = struct
  let ( let+ ) decoder f = map f decoder
  let ( and+ ) = both
end
