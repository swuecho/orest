let fail (reply : Http_harness.reply) message =
  failwith (Printf.sprintf "%s\nResponse body:\n%s" message reply.body)

let status expected (reply : Http_harness.reply) =
  if reply.status <> expected then
    fail reply
      (Printf.sprintf "HTTP status: expected %d, actual %d" expected reply.status)

let parse reply =
  try Http_harness.json reply
  with Yojson.Json_error message -> fail reply ("Invalid response JSON: " ^ message)

let pointer path segment =
  (* Escape '~' before '/', so the slash escape itself is not escaped. *)
  let escaped =
    String.concat "~0" (String.split_on_char '~' segment)
    |> String.split_on_char '/' |> String.concat "~1"
  in
  path ^ "/" ^ escaped

let show = Yojson.Safe.to_string

let rec difference path expected actual =
  let mismatch () =
    Some
      (Printf.sprintf "JSON at %s: expected %s, actual %s" path (show expected)
         (show actual))
  in
  match (expected, actual) with
  | `Assoc expected, `Assoc actual ->
      let rec fields = function
        | [] -> (
            match
              List.find_opt (fun (key, _) -> not (List.mem_assoc key expected)) actual
            with
            | None -> None
            | Some (key, value) ->
                Some
                  (Printf.sprintf "JSON at %s: unexpected field with value %s"
                     (pointer path key) (show value)))
        | (key, value) :: rest -> (
            match List.assoc_opt key actual with
            | None ->
                Some
                  (Printf.sprintf "JSON at %s: expected %s, actual <missing>"
                     (pointer path key) (show value))
            | Some actual -> (
                match difference (pointer path key) value actual with
                | None -> fields rest
                | Some _ as error -> error))
      in
      fields expected
  | `List expected, `List actual ->
      let rec items index expected actual =
        match (expected, actual) with
        | [], [] -> None
        | e :: es, a :: rest -> (
            match difference (pointer path (string_of_int index)) e a with
            | None -> items (index + 1) es rest
            | Some _ as error -> error)
        | _ ->
            Some
              (Printf.sprintf "JSON at %s: expected array length %d, actual %d" path
                 (List.length expected + index)
                 (List.length actual + index))
      in
      items 0 expected actual
  | _ -> if expected = actual then None else mismatch ()

let json expected reply =
  match difference "$" expected (parse reply) with
  | None -> ()
  | Some message -> fail reply message

let values ~name (reply : Http_harness.reply) =
  let name = String.lowercase_ascii name in
  List.filter_map
    (fun (key, value) -> if String.lowercase_ascii key = name then Some value else None)
    reply.headers

let header ~name expected reply =
  let actual = values ~name reply in
  if not (List.mem expected actual) then
    fail reply
      (Printf.sprintf "Header %S: expected %S, actual %s" name expected
         (show (`List (List.map (fun value -> `String value) actual))))

let no_header ~name reply =
  if values ~name reply <> [] then
    fail reply (Printf.sprintf "Header %S: expected absent" name)

type validation_format = Details | Field_map

let validation ?(format = Details) ~field expected reply =
  let member key = function `Assoc fields -> List.assoc_opt key fields | _ -> None in
  let body = parse reply in
  let messages =
    match format with
    | Details -> (
        match member "details" body with
        | Some (`List details) ->
            List.filter_map
              (fun detail ->
                match (member "field" detail, member "message" detail) with
                | Some (`String key), Some (`String message) when key = field ->
                    Some message
                | _ -> None)
              details
        | _ -> fail reply "Validation: expected a details array")
    | Field_map -> (
        match member "errors" body with
        | Some (`Assoc fields) -> (
            match List.assoc_opt field fields with
            | None -> []
            | Some (`List messages) ->
                List.map
                  (function
                    | `String message -> message
                    | _ -> fail reply "Validation: expected string messages")
                  messages
            | _ -> fail reply "Validation: expected an array of messages")
        | _ -> fail reply "Validation: expected an errors object")
  in
  if not (List.mem expected messages) then
    fail reply
      (Printf.sprintf "Validation field %S: expected message %S, actual %s" field
         expected
         (show (`List (List.map (fun value -> `String value) messages))))
