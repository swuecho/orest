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

let parse_value ~field decoder value =
  decoder value |> Result.map_error (App_error.invalid field)

let array_schema items = `Assoc [ ("type", `String "array"); ("items", items) ]

let path ?description ~name ~schema decoder =
  let decode request =
    Dream.param request name |> parse_value ~field:name decoder |> Lwt.return
  in
  {
    parameters = [ parameter ?description ~required:true ~location:`Path ~name schema ];
    decode;
  }

let required_query ?description ~name ~schema decoder =
  let decode request =
    match Dream.query request name with
    | None -> Lwt_result.fail (App_error.invalid name "is required")
    | Some value -> parse_value ~field:name decoder value |> Lwt.return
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
        | None -> Lwt_result.return None
        | Some value ->
            parse_value ~field:name decoder value
            |> Result.map Option.some |> Lwt.return);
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
    parse_all (Dream.queries request name) [] |> Lwt.return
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
    | None -> Lwt_result.fail (App_error.invalid name "is required")
    | Some value -> parse_value ~field:name decoder value |> Lwt.return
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
        | None -> Lwt_result.return None
        | Some value ->
            parse_value ~field:name decoder value
            |> Result.map Option.some |> Lwt.return);
  }

let map f decoder =
  { decoder with decode = (fun request -> decoder.decode request |> Lwt_result.map f) }

let map_result ~field f decoder =
  let decode request =
    let open Lwt_result.Syntax in
    let* value = decoder.decode request in
    f value |> Result.map_error (App_error.invalid field) |> Lwt.return
  in
  { decoder with decode }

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
