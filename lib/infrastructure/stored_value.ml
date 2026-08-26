let decoding_failure ~operation ~field message =
  App_error.infrastructure_failure ~component:"postgresql" ~operation
    ~kind:App_error.Unexpected
    ~diagnostic:(Printf.sprintf "invalid stored value for %s: %s" field message)

let parse ~operation ~field parser value =
  parser value |> Result.map_error (decoding_failure ~operation ~field)

let map_list decode values =
  let open Result.Syntax in
  let rec loop decoded = function
    | [] -> Ok (List.rev decoded)
    | value :: rest ->
        let* value = decode value in
        loop (value :: decoded) rest
  in
  loop [] values

let map_first decode = function
  | [] -> Ok None
  | value :: _ ->
      let open Result.Syntax in
      let+ value = decode value in
      Some value

let parse_option ~operation ~field parser = function
  | None -> Ok None
  | Some value ->
      let open Result.Syntax in
      let+ value = parse ~operation ~field parser value in
      Some value

let parse_list ~operation ~field parser values =
  map_list (parse ~operation ~field parser) values
