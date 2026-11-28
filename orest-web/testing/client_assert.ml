module Client = Orest_web_client.Client

let ok = function
  | Ok value -> value
  | Error error -> failwith (Format.asprintf "unexpected %a" Client.pp_error error)

let status expected = function
  | Error (Client.Status { status; _ }) when status = expected -> ()
  | Ok _ -> failwith (Printf.sprintf "expected HTTP %d, got a success" expected)
  | Error error ->
      failwith
        (Format.asprintf "expected HTTP %d, got %a" expected Client.pp_error error)

let error_code expected expected_code = function
  | Error (Client.Status { status; code = Some code; _ })
    when status = expected && String.equal code expected_code ->
      ()
  | Ok _ ->
      failwith
        (Printf.sprintf "expected HTTP %d (%s), got a success" expected expected_code)
  | Error error ->
      failwith
        (Format.asprintf "expected HTTP %d (%s), got %a" expected expected_code
           Client.pp_error error)

let validation ~field expected = function
  | Error (Client.Status { status = 422; details; _ }) ->
      let messages =
        List.filter_map
          (fun (key, message) -> if String.equal key field then Some message else None)
          details
      in
      if not (List.mem expected messages) then
        failwith
          (Printf.sprintf "Validation field %S: expected message %S, actual [%s]" field
             expected
             (String.concat "; " (List.map (Printf.sprintf "%S") messages)))
  | Ok _ ->
      failwith
        (Printf.sprintf "expected HTTP 422 validation error on %S, got a success" field)
  | Error error ->
      failwith
        (Format.asprintf "expected HTTP 422 validation error on %S, got %a" field
           Client.pp_error error)
