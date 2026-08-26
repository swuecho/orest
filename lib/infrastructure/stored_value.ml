let decoding_failure ~operation ~field message =
  App_error.infrastructure_failure ~component:"postgresql" ~operation
    ~kind:App_error.Unexpected
    ~diagnostic:(Printf.sprintf "invalid stored value for %s: %s" field message)

let parse ~operation ~field parser value =
  parser value |> Result.map_error (decoding_failure ~operation ~field)

let map_list decode values =
  let rec loop decoded = function
    | [] -> Ok (List.rev decoded)
    | value :: rest -> (
        match decode value with
        | Ok value -> loop (value :: decoded) rest
        | Error _ as error -> error)
  in
  loop [] values

let map_first decode = function
  | [] -> Ok None
  | value :: _ -> Result.map Option.some (decode value)

let parse_list ~operation ~field parser values =
  map_list (parse ~operation ~field parser) values
