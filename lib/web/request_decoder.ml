type 'a t = {
  parameters : Api_contract.parameter list;
  decode : Dream.request -> ('a, App_error.t) result;
}

let parameters decoder = decoder.parameters
let decode decoder = decoder.decode
let succeed value = { parameters = []; decode = (fun _request -> Ok value) }

let parameter ?description ~required ~location ~name schema =
  ({ name; location; required; description; schema } : Api_contract.parameter)

let parse_value ~field decoder value =
  decoder value |> Result.map_error (App_error.invalid field)

let array_schema items = `Assoc [ ("type", `String "array"); ("items", items) ]

let path ?description ~name ~schema decoder =
  let decode request = Dream.param request name |> parse_value ~field:name decoder in
  {
    parameters = [ parameter ?description ~required:true ~location:`Path ~name schema ];
    decode;
  }

let required_query ?description ~name ~schema decoder =
  let decode request =
    match Dream.query request name with
    | None -> Error (App_error.invalid name "is required")
    | Some value -> parse_value ~field:name decoder value
  in
  {
    parameters = [ parameter ?description ~required:true ~location:`Query ~name schema ];
    decode;
  }

let optional_query ?description ~name ~schema decoder =
  {
    parameters =
      [ parameter ?description ~required:false ~location:`Query ~name schema ];
    decode =
      (fun request ->
        match Dream.query request name with
        | None -> Ok None
        | Some value -> parse_value ~field:name decoder value |> Result.map Option.some);
  }

let repeated_query ?description ~name ~schema decoder =
  let decode request =
    let rec parse_all values parsed =
      match values with
      | [] -> Ok (List.rev parsed)
      | value :: rest -> (
          match parse_value ~field:name decoder value with
          | Ok value -> parse_all rest (value :: parsed)
          | Error _ as error -> error)
    in
    parse_all (Dream.queries request name) []
  in
  {
    parameters =
      [
        parameter ?description ~required:false ~location:`Query ~name
          (array_schema schema);
      ];
    decode;
  }

let required_header ?description ~name ~schema decoder =
  let decode request =
    match Dream.header request name with
    | None -> Error (App_error.invalid name "is required")
    | Some value -> parse_value ~field:name decoder value
  in
  {
    parameters =
      [ parameter ?description ~required:true ~location:`Header ~name schema ];
    decode;
  }

let optional_header ?description ~name ~schema decoder =
  {
    parameters =
      [ parameter ?description ~required:false ~location:`Header ~name schema ];
    decode =
      (fun request ->
        match Dream.header request name with
        | None -> Ok None
        | Some value -> parse_value ~field:name decoder value |> Result.map Option.some);
  }

let map f decoder =
  { decoder with decode = (fun request -> decoder.decode request |> Result.map f) }

let map_result ~field f decoder =
  let decode request =
    let open Result.Syntax in
    let* value = decoder.decode request in
    f value |> Result.map_error (App_error.invalid field)
  in
  { decoder with decode }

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

let string value = Ok value

let nonempty_string value =
  let value = String.trim value in
  if String.equal value "" then Error "can't be blank" else Ok value

let int32 value =
  match Int32.of_string_opt value with
  | Some value -> Ok value
  | None -> Error "is invalid"

let int64 value =
  match Int64.of_string_opt value with
  | Some value -> Ok value
  | None -> Error "is invalid"

module Syntax = struct
  let ( let+ ) decoder f = map f decoder
  let ( and+ ) = both
end
